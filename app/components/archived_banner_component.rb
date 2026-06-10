# A read-only strip shown on a channel's pages while it is archived. The owner sees
# a Restore shortcut into the Settings tab (gated by the policy, never inline).
class ArchivedBannerComponent < ApplicationComponent
  def initialize(channel:)
    @channel = channel
  end

  def render?
    @channel.archived?
  end
end
