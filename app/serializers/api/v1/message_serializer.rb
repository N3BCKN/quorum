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
          edited_at: @message.edited_at&.iso8601,         # nil → null (never edited)
          # Threads (THREADS-API) — additive. parent_message_id is null for a root/main-
          # stream message, set to its root for a reply (single-level). reply_count maps
          # to the denormalized replies_count counter: the real count on a root, always 0
          # on a reply (a reply never accrues its own replies). Both tolerated by existing
          # clients (new keys); they never change the meaning of the fields above.
          parent_message_id: @message.parent_message_id,
          reply_count: @message.replies_count
        }
      end
    end
  end
end
