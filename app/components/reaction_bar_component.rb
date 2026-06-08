# The grouped emoji reaction bar under a message. Shared by MessageComponent
# (rooms) and DmMessageComponent (DMs) so the pill markup lives in ONE place.
#
# Viewer-agnostic by design: each pill carries the reactor account ids as a data
# attribute and reaction_bar_controller applies the per-viewer "mine" highlight
# client-side (same trick as the DM bubble's .dm-own). That lets a single
# broadcast fragment be correct for every subscriber.
#
# `reactor_names` maps account_id -> the name to show in the "who reacted" tooltip
# (per-channel display_name in rooms, global account_name in DMs), resolved once by
# the caller. Reactions are preloaded by the page services, so grouping/counting
# happens in memory here — never COUNT(*) per message (scalability).
class ReactionBarComponent < ApplicationComponent
  def initialize(message:, reactor_names: {})
    @message = message
    @reactor_names = reactor_names
  end

  # One entry per distinct emoji, ordered stably by first-reacted (lowest id) so
  # the bar doesn't reshuffle across re-renders.
  def groups
    @message.reactions.group_by(&:emoji).map do |emoji, reactions|
      ids = reactions.map(&:account_id)
      {
        emoji: emoji,
        count: reactions.size,
        account_ids: ids,
        names: ids.filter_map { |id| @reactor_names[id] },
        sort_key: reactions.map(&:id).min
      }
    end.sort_by { |g| g[:sort_key] }
  end

  def emoji_choices
    Reaction::EMOJI
  end

  def reactions_path
    helpers.message_reactions_path(@message)
  end

  # How many reactor names to spell out in the "who reacted" tooltip before
  # collapsing the rest into "+N" — bounds tooltip/markup size on a hot message.
  TOOLTIP_NAME_LIMIT = 12

  # Tooltip text: who reacted with this emoji, truncated to keep the fragment
  # bounded (falls back to the count if no names could be resolved).
  def tooltip_for(group)
    names = group[:names]
    return "#{group[:count]} reaction" if names.empty?

    shown = names.first(TOOLTIP_NAME_LIMIT)
    extra = names.size - shown.size
    extra.positive? ? "#{shown.join(", ")} +#{extra}" : shown.join(", ")
  end
end
