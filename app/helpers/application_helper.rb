module ApplicationHelper
  # Initials for avatar/icon tiles, e.g. "Northbridge Capital" → "NC".
  # Defined here so both plain ERB views and ViewComponents (which delegate via
  # ApplicationComponent#initials_for) share one implementation.
  def initials_for(name)
    return "?" if name.blank?

    name.split.first(2).map { |word| word[0] }.join.upcase
  end

  # Tailwind bg-* class for a user-set status dot. Technical/live presence is a
  # realtime concern (DM-2); this reflects the Account#status enum only.
  def dm_status_color(status)
    case status.to_s
    when "online" then "bg-online"
    when "away"   then "bg-away"
    when "dnd"    then "bg-dnd"
    else "bg-text-dark-2/40"
    end
  end
end
