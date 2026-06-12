module Api
  module V1
    # Explicit projection of a Reaction (never model.to_json). Mirrors the other API-3
    # serializers: a plain object with as_json, only the whitelisted keys, ISO8601 times.
    class ReactionSerializer
      def initialize(reaction)
        @reaction = reaction
      end

      def as_json(*)
        {
          id: @reaction.id,
          emoji: @reaction.emoji,
          message_id: @reaction.message_id,
          account_id: @reaction.account_id,
          created_at: @reaction.created_at.iso8601
        }
      end
    end
  end
end
