# One unread badge, reused for every nav target (channel rail tile, room row,
# conversation row, DM icon) AND for every live broadcast — the SAME component
# renders on first paint and on Turbo replace, so markup is never duplicated in JS
# (mirrors PresenceDotComponent).
#
# `count` is total unread; `mentions` is how many of those are @-mentions. A
# mention turns the pill red with an "@" — the separate mention indicator the brief
# asks for — while the number stays the unread count. The span ALWAYS renders (even
# at zero, empty) so its stable id is a valid broadcast_replace_to target.
class UnreadBadgeComponent < ApplicationComponent
  def initialize(dom_id:, count:, mentions: 0)
    @dom_id = dom_id
    @count = count.to_i
    @mentions = mentions.to_i
  end

  def render? = true

  def visible? = @count.positive?

  def mention? = @mentions.positive?

  def label
    @count > Unread::MAX_DISPLAY ? "#{Unread::MAX_DISPLAY}+" : @count.to_s
  end

  def title
    parts = [ "#{@count} unread" ]
    parts << "#{@mentions} mention#{'s' unless @mentions == 1}" if mention?
    parts.join(", ")
  end

  # Red = contains a mention; accent = general unread only. The ring (matching the
  # dark nav surfaces) is baked into the pill so it survives a live Turbo replace
  # — the broadcasting job is context-blind and can't re-add wrapper styling. On an
  # in-row badge the ring colour ≈ the row background, so it stays invisible.
  def pill_classes
    base = "inline-flex items-center justify-center min-w-[18px] h-[18px] px-1 " \
           "rounded-full text-[11px] font-semibold leading-none tabular-nums ring-2 ring-ink-2"
    mention? ? "#{base} bg-dnd text-white" : "#{base} bg-accent text-white"
  end
end
