module ApplicationHelper
  # Initials for avatar/icon tiles, e.g. "Northbridge Capital" → "NC".
  # Defined here so both plain ERB views and ViewComponents (which delegate via
  # ApplicationComponent#initials_for) share one implementation.
  def initials_for(name)
    return "?" if name.blank?

    name.split.first(2).map { |word| word[0] }.join.upcase
  end
end
