# One row in the @-autocomplete tooltip. Rendered server-side as a collection by
# the Mentionables endpoints and spliced into the menu by mention_controller; the
# row carries the GLOBAL account_name in a data attribute because that — not the
# per-channel display_name shown as the label — is what the mention targets.
class MentionSuggestionComponent < ApplicationComponent
  with_collection_parameter :suggestion

  def initialize(suggestion:)
    @suggestion = suggestion
  end

  # The per-channel display_name when we have one (rooms), else the global handle.
  def label
    @suggestion.display_name.presence || @suggestion.account_name
  end

  def account_name
    @suggestion.account_name
  end

  # Show the @handle as a secondary line only when it differs from the label, so a
  # DM row (label already the handle) doesn't print it twice.
  def show_handle?
    label != account_name
  end
end
