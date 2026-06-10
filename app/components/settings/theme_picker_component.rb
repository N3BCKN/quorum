# Three theme cards (Default / Dim / High contrast) for Settings → Appearance.
# `active` is the current theme key (from ApplicationHelper#current_theme); the
# matching card is rendered pre-selected. theme_controller handles live switching
# and moves the selected styling client-side, so the markup here is the initial,
# server-rendered state (no FOUC).
class Settings::ThemePickerComponent < ApplicationComponent
  THEMES = [
    { key: "default",  label: "Default" },
    { key: "dim",      label: "Dim" },
    { key: "contrast", label: "High contrast" }
  ].freeze

  def initialize(active:)
    @active = active
  end

  def themes
    THEMES
  end

  def active?(key)
    key == @active
  end

  def card_classes(key)
    base = "rounded-xl border-2 overflow-hidden t-fast"
    if active?(key)
      "#{base} border-accent ring-2 ring-accent/15"
    else
      "#{base} border-border hover:border-text-2/40"
    end
  end

  def label_classes(key)
    active?(key) ? "text-text font-semibold" : "text-text-2"
  end
end
