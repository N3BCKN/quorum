# The in-composer voice recorder UI (record timer + stop/cancel, then audio preview
# + send/discard) plus the hidden file field the recorded blob is injected into.
# Shared by both composers (room + DM) so the recorder looks and behaves identically.
# Targets resolve against the `voice-recorder` Stimulus controller on the enclosing
# composer div. `form` is the form builder so the hidden :voice_note field posts with
# the message.
class VoiceRecorderPanelComponent < ApplicationComponent
  def initialize(form:)
    @form = form
  end
end
