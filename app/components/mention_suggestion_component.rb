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
  # For a collective (@everyone / @here) the label is the literal token with the @.
  def label
    return "@#{@suggestion.account_name}" if collective?

    @suggestion.display_name.presence || @suggestion.account_name
  end

  def account_name
    @suggestion.account_name
  end

  def collective?
    @suggestion.collective?
  end

  # Secondary line: the scope hint for a collective, else the @handle when it differs
  # from the label (so a DM row, whose label is already the handle, doesn't print twice).
  def subtitle
    return @suggestion.subtitle if collective?

    "@#{account_name}" if label != account_name
  end
end
