module Api
  module V1
    # Explicit public projection of a Message — this IS the API contract.
    #
    # body is RAW Markdown (the stored column), not server-rendered HTML: it matches
    # storage, adds no formatter/XSS surface, and a future ?format=html stays additive.
    #
    # author is the MINIMAL identity projection. `display_name` is the author's
    # per-channel Membership name (NOT Account#account_name) and is INJECTED by the
    # caller — the serializer never queries, so a page of messages costs ONE batched
    # membership lookup, not one per row (see Api::V1::MessagesController). nil when the
    # author has left the channel, or for a Conversation message (no per-channel name).
    class MessageSerializer
      def initialize(message, display_name: nil)
        @message = message
        @display_name = display_name
      end

      def as_json(*)
        {
          id: @message.id,
          body: @message.body,
          author: {
            id: @message.author_id,
            account_name: @message.author.account_name,  # author preloaded via includes(:author)
            display_name: @display_name
          },
          created_at: @message.created_at.iso8601,
          edited_at: @message.edited_at&.iso8601          # nil → null (never edited)
        }
      end
    end
  end
end
