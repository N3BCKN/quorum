module Api
  module V1
    # Read endpoints for Channels and their Rooms. Access is enforced ENTIRELY by the
    # existing Action Policy (ChannelPolicy / RoomPolicy) — the same boundary as the web
    # app — never by re-deriving rules here. Inaccessible resources collapse to a neutral
    # 404 via the shared error contract (anti-enumeration).
    class ChannelsController < BaseController
      # #index authorizes through the relation scope (the scope IS the boundary), so it
      # opts out of the per-record verify_authorized and asserts the scope ran instead —
      # same idiom as the web ChannelsController / ConversationsController.
      skip_verify_authorized only: :index
      verify_authorized_scoped only: :index

      before_action :set_channel, only: %i[show rooms]

      # GET /api/v1/channels — public.active channels OR private channels the token's
      # account actively belongs to (archived excluded). Never leaks a non-member's
      # private channel. Keyset on ascending id.
      def index
        scope = authorized_scope(Channel.all)

        if (cursor = decoded_cursor(arity: 1))
          scope = scope.where("channels.id > ?", Integer(cursor[0]))
        end

        rows      = scope.order(:id).limit(page_limit + 1).to_a
        next_page = rows.size > page_limit
        records   = rows.first(page_limit)

        render_page(
          records,
          next_page: next_page,
          serialize_with: ->(channel) { ChannelSerializer.new(channel).as_json },
          cursor_for: ->(channel) { [ channel.id ] }
        )
      end

      # GET /api/v1/channels/:id — a denied read (ChannelPolicy#show? false for a
      # non-member of a private channel) raises Unauthorized → neutral 404.
      def show
        authorize! @channel

        render json: { data: ChannelSerializer.new(@channel).as_json }
      end

      # GET /api/v1/channels/:id/rooms — the channel must be visible first (else a
      # non-member could probe a private channel's existence via its rooms), then the
      # rooms are filtered by RoomPolicy#relation_scope (role >= min_role, position
      # order; none if not an active member). Rooms are bounded per channel, so the
      # whole authorized set is returned with next_cursor: null (uniform envelope).
      def rooms
        authorize! @channel, to: :show?

        rooms = authorized_scope(@channel.rooms, scope_options: { channel: @channel }).to_a

        render_page(
          rooms,
          next_page: false,
          serialize_with: ->(room) { RoomSerializer.new(room).as_json },
          cursor_for: ->(_room) { [] }
        )
      end

      private

      # Numeric-id addressing (matches the serializer `id` and /me). A missing id raises
      # RecordNotFound → the same neutral 404 as a denied read.
      def set_channel
        @channel = Channel.find(params[:id])
      end
    end
  end
end
