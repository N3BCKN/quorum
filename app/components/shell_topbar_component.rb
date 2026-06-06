# The main-column top bar: mobile drawer toggle, channel/room title, a slot for
# inline meta/actions, and the details-panel toggle.
class ShellTopbarComponent < ApplicationComponent
  renders_one :actions

  def initialize(title:, glyph: "#")
    @title = title
    @glyph = glyph
  end
end
