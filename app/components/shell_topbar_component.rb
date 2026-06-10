# The main-column top bar: mobile drawer toggle, channel/room title, a slot for
# inline meta/actions, and the details-panel toggle.
class ShellTopbarComponent < ApplicationComponent
  renders_one :actions
  # In-context search entry (the magnifying-glass + modal). Supplied per page so the
  # component stays generic — no scope knowledge lives here.
  renders_one :search

  def initialize(title:, glyph: "#")
    @title = title
    @glyph = glyph
  end
end
