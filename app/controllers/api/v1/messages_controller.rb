module Api
  module V1
    # Read endpoints for Messages. The access boundary is the SAME as the UI:
    #   - room history: RoomPolicy#show? (active membership + rank >= room.min_role)
    #   - single message: Message.searchable_by (covers Room AND Conversation messages)
    # Soft-deleted messages are EXCLUDED (the API omits tombstones, unlike the web UI).
    class MessagesController < BaseController
      # #show and #replies authorize by loading through the searchable_by boundary scope (a
      # denied message is simply absent → RecordNotFound → neutral 404), so there's no record
      # to authorize! — opt out of verify_authorized for them, like the web SavedMessages flow.
      skip_verify_authorized only: %i[show replies]

      # GET /api/v1/rooms/:room_id/messages — newest-first keyset page over the room's
      # kept messages. Authorizing the room is sufficient: for a Room the room boundary
      # IS the message boundary. Eager-loads authors and batch-loads per-channel display
      # names so the page costs a constant number of queries (no N+1).
      def index
        room = Room.find(params[:room_id])
        authorize! room, to: :show?, with: RoomPolicy

        # Default: root messages only — the main stream (parent_message_id IS NULL), the
        # natural continuation of what this endpoint returned before threads existed. An
        # integrator who wants a flat firehose of everything (roots + thread replies) opts
        # in with ?include_thread_replies=true (THREADS-API, additive). The root-only path
        # is byte-for-byte the prior query, so existing clients see no change.
        scope = room.messages.kept.includes(:author)
        scope = scope.where(parent_message_id: nil) unless include_thread_replies?

        if (cursor = decoded_cursor(arity: 2))
          scope = scope.before_cursor(Time.iso8601(cursor[0]), Integer(cursor[1]))
        end

        rows      = scope.order(created_at: :desc, id: :desc).limit(page_limit + 1).to_a
        next_page = rows.size > page_limit
        records   = rows.first(page_limit)

        display_names = display_names_for(room.channel, records)

        render_page(
          records,
          next_page: next_page,
          serialize_with: ->(message) {
            MessageSerializer.new(message, display_name: display_names[message.author_id]).as_json
          },
          cursor_for: ->(message) { [ message.created_at.iso8601(6), message.id ] }
        )
      end

      # GET /api/v1/messages/:id — one message, gated by the boundary scope. `.kept`
      # excludes soft-deleted messages (searchable_by enforces access but not tombstone
      # state, so without it a deleted message's raw body would leak by id). An
      # inaccessible, nonexistent, OR soft-deleted message is indistinguishable: all → 404.
      def show
        message = Message.searchable_by(current_account).kept.includes(:author).find(params[:id])

        render json: { data: MessageSerializer.new(message, display_name: display_name_for(message)).as_json }
      end

      # GET /api/v1/messages/:id/replies — a root message's flat thread of replies, newest-
      # first keyset page (the SAME cursor contract as the room timeline). :id must be a
      # ROOT: the boundary lookup requires accessible + kept + parent_message_id IS NULL, so a
      # reply id, a deleted/inaccessible root, or a missing id all collapse to a neutral 404
      # (single-level: a reply has no replies of its own). Soft-deleted replies are omitted.
      def replies
        root = Message.searchable_by(current_account).kept
                      .where(parent_message_id: nil).find(params[:id])

        scope = root.replies.kept.includes(:author)

        if (cursor = decoded_cursor(arity: 2))
          scope = scope.before_cursor(Time.iso8601(cursor[0]), Integer(cursor[1]))
        end

        rows      = scope.order(created_at: :desc, id: :desc).limit(page_limit + 1).to_a
        next_page = rows.size > page_limit
        records   = rows.first(page_limit)

        # A root is a Room message (threads are rooms-only this phase), so its channel
        # resolves the per-channel display names — batched once, no N+1.
        display_names = display_names_for(root.messageable.channel, records)

        render_page(
          records,
          next_page: next_page,
          serialize_with: ->(message) {
            MessageSerializer.new(message, display_name: display_names[message.author_id]).as_json
          },
          cursor_for: ->(message) { [ message.created_at.iso8601(6), message.id ] }
        )
      end

      # POST /api/v1/rooms/:room_id/messages — post a message AS the token owner, through
      # the SAME CreateRoomMessage pipeline as the composer (mentions, broadcast, unread
      # fan-out, offline notify). Requires the "write" scope (any non-GET is a write —
      # require_scope rejects a read-only token with 403 before this runs) and the same
      # MessagePolicy#create? gate as the UI (restricted/locked room, archived channel,
      # non-member, rank-below-min_role → 403). @everyone stays gated by mention_everyone?.
      #
      # === EXTENSION POINT (v1.1): Idempotency-Key ===============================
      # A future slice reads request.headers["Idempotency-Key"], looks it up in a
      # Redis store keyed by (token, key), and on a hit returns the original message
      # instead of creating a duplicate (bots retry after a network timeout). Not built
      # now — a correct version needs a race-safe store, which shouldn't gate this slice.
      # ===========================================================================
      def create
        room = Room.find(params[:room_id])

        # Thread reply (THREADS-API, additive): an optional parent_message_id turns this
        # into a reply. Resolve the parent in the room's ROOT scope FIRST (mirrors the UI's
        # RoomThreadsController#set_root) — a missing id, a foreign-room id, or a reply id is
        # absent here → RecordNotFound → neutral 404. A soft-deleted root IS found and reaches
        # the model, which rejects it with an informative 422 (thread_reply_parent_not_deleted).
        # nil when no parent is given → an ordinary main-stream message, unchanged.
        parent = resolve_parent_message(room)

        # Built-in slash commands run through the SAME shared dispatcher as the UI, so a
        # bot posting "/shrug" or "/away" behaves identically to a human in the composer.
        # Action/unknown commands never build a message (handled below); content commands
        # (/shrug, /me) supply a transformed body + action flag and post normally.
        result = SlashCommandDispatcher.call(body: message_params[:body], account: current_account)
        case result.kind
        when :handled, :error
          # Action/unknown commands build no message. Gate on the room's show? (read
          # access, NOT post?) — an action command works even in a locked room, and this
          # also satisfies verify_authorized for these no-message branches.
          authorize! room, to: :show?, with: RoomPolicy
          if result.error
            return render_api_error(code: "unknown_command", status: :unprocessable_entity, message: result.error)
          end

          return render json: { data: { type: "command_result", detail: result.notice } }, status: :ok
        when :content
          message = room.messages.new(body: result.body, action: result.action, author: current_account, parent_message: parent)
        else # :passthrough
          message = room.messages.new(body: message_params[:body], author: current_account, parent_message: parent)
        end

        authorize! message, to: :create?

        unless CreateRoomMessage.call(message: message, can_everyone: allowed_to?(:mention_everyone?, room))
          raise ActiveRecord::RecordInvalid, message # → existing 422 envelope (field, code)
        end

        render json: { data: MessageSerializer.new(message, display_name: display_name_for(message)).as_json },
               status: :created
      end

      private

      # Body only — the API does not accept uploads (images/voice/documents) in this slice.
      # parent_message_id (optional, THREADS-API) makes a post a reply; resolved + validated
      # via resolve_parent_message and the shared pipeline, never trusted as a raw id.
      def message_params
        params.require(:message).permit(:body, :parent_message_id)
      end

      # Resolve an optional thread parent for #create. Scoped to the room's ROOT messages so
      # a bad id / foreign-room id / reply id raises RecordNotFound → neutral 404; nil when no
      # parent is requested. (A soft-deleted root is intentionally still found here — the model
      # turns it into a 422, which is more informative than hiding it as a 404.)
      def resolve_parent_message(room)
        parent_id = message_params[:parent_message_id]
        return nil if parent_id.blank?

        room.messages.where(parent_message_id: nil).find(parent_id)
      end

      # ?include_thread_replies=true flattens the room index to roots + replies. Rails'
      # boolean cast: "true"/"1" → true, absent/"false"/"0" → false (the default).
      def include_thread_replies?
        ActiveModel::Type::Boolean.new.cast(params[:include_thread_replies])
      end

      # ONE membership query for the whole page: { account_id => per-channel display_name }.
      # Mirrors RoomMessagePage#author_names. An author who has left the channel is absent
      # from the map → display_name: null (graceful; the message still renders).
      def display_names_for(channel, messages)
        author_ids = messages.map(&:author_id).uniq
        return {} if author_ids.empty?

        channel.memberships.where(account_id: author_ids).pluck(:account_id, :display_name).to_h
      end

      # Single-message display name: a Room message uses the author's per-channel
      # Membership name; a Conversation (DM) message has no per-channel identity → nil.
      def display_name_for(message)
        messageable = message.messageable
        return nil unless messageable.is_a?(Room)

        messageable.channel.memberships.where(account_id: message.author_id).pick(:display_name)
      end
    end
  end
end
