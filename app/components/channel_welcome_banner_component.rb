# Soft, one-time welcome shown to a brand-new member at the top of the room area
# (and on the channel landing). Slack-like, NOT a blocking modal: it never gates
# interaction. Visibility is decided in ONE place (render?) — the channel has a
# welcome_message AND this member has not dismissed it yet (welcomed_at NULL).
#
# Dismissal ("Got it" / ✕) PATCHes ChannelWelcomesController#update, which sets
# welcomed_at and Turbo-removes this element by its dom id. The id is shared with
# the controller via .dom_id so the remove target always matches.
class ChannelWelcomeBannerComponent < ApplicationComponent
  def self.dom_id(membership) = "welcome-banner-#{membership.id}"

  # room/pinned_count are only meaningful in a room context; on the channel landing
  # room is nil, so the "View channel guidelines" (pinned panel) button is omitted.
  def initialize(channel:, membership:, room: nil, pinned_count: 0)
    @channel = channel
    @membership = membership
    @room = room
    @pinned_count = pinned_count
  end

  def render?
    @channel.welcome_message.present? &&
      @membership&.status_active? && !@membership.welcomed?
  end

  private

  def banner_id = self.class.dom_id(@membership)

  # Same safe Markdown pipeline as messages — no new render path, no raw HTML.
  def body_html
    MessageFormatter.render(@channel.welcome_message)
  end

  # Pinned ("guidelines") is per-ROOM and only reachable where the pinned-panel
  # Stimulus controller exists (rooms/show). Hide the link when there's no room
  # context or nothing pinned — never a dead link.
  def show_guidelines?
    @room.present? && @pinned_count.to_i.positive?
  end
end
