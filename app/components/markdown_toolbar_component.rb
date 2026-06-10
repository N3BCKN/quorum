# Compact formatting toolbar shown above the composer textarea. Pure presentation
# — the buttons dispatch to the `markdown` Stimulus controller (which must be on
# an ancestor with the textarea as its `input` target). Shared by the room and DM
# composers so both stay identical.
class MarkdownToolbarComponent < ApplicationComponent
end
