# A single channel-member row: avatar + live presence dot + per-channel
# display_name + role. Clicking opens the account's profile card. Shared by the
# details-panel quick-pick and the full "See all members" panel, so both render
# identically and get live presence-dot updates.
#
# The wrapping container supplies `data-controller="presence profile-card"` and the
# batched `online_ids` Set; this row never touches Redis itself.
class MemberRowComponent < ApplicationComponent
  def initialize(membership:, channel:, online:)
    @membership = membership
    @channel = channel
    @online = online
  end
end
