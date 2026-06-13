module Api
  module V1
    # Read endpoints for Messages. The access boundary is the SAME as the UI:
    #   - room history: RoomPolicy#show? (active membership + rank >= room.min_role)
    #   - single message: Message.searchable_by (covers Room AND Conversation messages)
    # Soft-deleted messages are EXCLUDED (the API omits tombstones, unlike the web UI).
    class MessagesController < BaseController
      # #show authorizes by loading through the searchable_by boundary scope (a denied
      # message is simply absent → RecordNotFound → neutral 404), so there's no record to
      # authorize! — opt out of verify_authorized for it, like the web SavedMessages flow.
      skip_verify_authorized only: :show

      # GET /api/v1/rooms/:room_id/messages — newest-first keyset page over the room's
      # kept messages. Authorizing the room is sufficient: for a Room the room boundary
      # IS the message boundary. Eager-loads authors and batch-loads per-channel display
      # names so the page costs a constant number of queries (no N+1).
      def index
        room = Room.find(params[:room_id])
        authorize! room, to: :show?, with: RoomPolicy

        # Root messages only — thread replies (parent_message_id set) are not part of
        # the room timeline and have no API surface this phase (THREADS-1).
        scope = room.messages.kept.where(parent_message_id: nil).includes(:author)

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
          message = room.messages.new(body: result.body, action: result.action, author: current_account)
        else # :passthrough
          message = room.messages.new(body: message_params[:body], author: current_account)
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
      def message_params
        params.require(:message).permit(:body)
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
