class ApplicationComponent < ViewComponent::Base
  # dom_id/dom_class for Turbo Stream targets that must match controller-side ids.
  include ActionView::RecordIdentifier

  # Initials for avatar/icon tiles, e.g. "Northbridge Capital" → "NC".
  def initials_for(name)
    return "?" if name.blank?

    name.split.first(2).map { |word| word[0] }.join.upcase
  end
end
