# The "add reaction" trigger + curated emoji popover, rendered INSIDE the message
# action toolbar (next to save/pin/edit/delete) — Slack-style: the trigger is only
# visible when the toolbar is (hover/focus on desktop, always on touch), not a
# permanent icon under the message. Shared by MessageComponent (rooms) and
# DmMessageComponent (DMs).
#
# Self-contained emoji-picker unit: owns the `emoji-picker` Stimulus controller
# (toggle + on-screen positioning + outside-click/Escape). The picker buttons POST
# the toggle through `reaction-bar#toggle`, whose controller now lives on the
# message ROW so it spans both these buttons and the pills (ReactionBarComponent)
# at the bottom of the message.
class ReactionPickerComponent < ApplicationComponent
  def initialize(message:)
    @message = message
  end

  def emoji_choices
    Reaction::EMOJI
  end
end
