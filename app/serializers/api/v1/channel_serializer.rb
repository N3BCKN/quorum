module Api
  module V1
    # Explicit public projection of a Channel — this IS the API contract. ONLY the fields
    # below are exposed; never call as_json/to_json on the model so a column added later
    # can't leak. `owner_id`, `welcome_message`, `archived_at` are absent by construction.
    class ChannelSerializer
      def initialize(channel)
        @channel = channel
      end

      def as_json(*)
        {
          id: @channel.id,
          name: @channel.name,
          slug: @channel.slug,
          visibility: @channel.visibility,        # enum label ("public"/"private")
          description: @channel.description,
          # Counter-cache column (channels.memberships_count) — O(1), never COUNT(*).
          members_count: @channel.memberships_count
        }
      end
    end
  end
end
