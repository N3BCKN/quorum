# A reusable intro / empty-state block (e.g. "no messages yet", "select a room").
# Pass action buttons via the block.
class EmptyStateComponent < ApplicationComponent
  def initialize(title:, subtitle: nil, glyph: "#")
    @title = title
    @subtitle = subtitle
    @glyph = glyph
  end
end
