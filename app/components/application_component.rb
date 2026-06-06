class ApplicationComponent < ViewComponent::Base
  # Initials for avatar/icon tiles, e.g. "Northbridge Capital" → "NC".
  def initials_for(name)
    return "?" if name.blank?

    name.split.first(2).map { |word| word[0] }.join.upcase
  end
end
