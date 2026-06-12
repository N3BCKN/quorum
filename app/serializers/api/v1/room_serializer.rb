module Api
  module V1
    # Explicit public projection of a Room — this IS the API contract. ONLY the fields
    # below are exposed; never call as_json/to_json on the model.
    class RoomSerializer
      def initialize(room)
        @room = room
      end

      def as_json(*)
        {
          id: @room.id,
          name: @room.name,
          slug: @room.slug,
          post_policy: @room.post_policy,         # enum label ("everyone"/"restricted"/"locked")
          min_role: @room.min_role                # enum label ("member"/…) or nil (open to all)
        }
      end
    end
  end
end
