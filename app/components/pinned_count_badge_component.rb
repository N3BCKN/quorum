# Tiny count badge overlaid on the "Pinned messages" panel-opener button, showing
# how many messages are pinned in this room/conversation. Mirrors UnreadBadgeComponent:
# the span ALWAYS renders (even at zero, empty) so its stable id is a valid
# broadcast_replace_to target — BroadcastPinJob re-renders it live on pin/unpin.
class PinnedCountBadgeComponent < ApplicationComponent
  def initialize(messageable:, count:)
    @messageable = messageable
    @count = count.to_i
  end

  def render? = true

  def visible? = @count.positive?

  def dom_id
    "pinned_count_#{@messageable.model_name.param_key}_#{@messageable.id}"
  end

  def label
    @count > 99 ? "99+" : @count.to_s
  end
end
