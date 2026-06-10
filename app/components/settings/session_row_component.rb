# One row in the "Active sessions" list: a device/browser parsed from the stored
# user_agent, its IP and creation time, and either a "This device" badge (current
# session) or a remote sign-out button (any other session).
class Settings::SessionRowComponent < ApplicationComponent
  def initialize(session:, current:)
    @session = session
    @current = current
  end

  # "Chrome on macOS", "Safari on iOS", or a sensible fallback.
  def device_label
    ua = @session.user_agent
    return "Unknown device" if ua.blank?

    browser = browser_name(ua)
    os = os_name(ua)
    return "Unknown device" if browser.nil? && os.nil?

    [ browser, os ].compact.join(" on ")
  end

  def signed_in_ago
    "Signed in #{helpers.time_ago_in_words(@session.created_at)} ago"
  end

  def full_timestamp
    @session.created_at.strftime("%b %-d, %Y · %l:%M %p").squeeze(" ")
  end

  def ip_label
    @session.ip_address.presence || "Unknown IP"
  end

  # :mobile for phones/tablets, :desktop otherwise — drives the icon shape.
  def device_kind
    %w[iOS Android].include?(os_name(@session.user_agent.to_s)) ? :mobile : :desktop
  end

  private

  # Minimal pure-Ruby UA sniffing — no gem (CLAUDE.md). Order matters: Edge/Chrome
  # share tokens, so check the more specific brand first.
  def browser_name(ua)
    case ua
    when /Edg(?:e|A|iOS)?\//   then "Edge"
    when /OPR\/|Opera/         then "Opera"
    when /Firefox\//           then "Firefox"
    when /Chrome\//            then "Chrome"
    when /Safari\//            then "Safari"
    end
  end

  def os_name(ua)
    case ua
    when /iPhone|iPad|iPod/    then "iOS"
    when /Android/             then "Android"
    when /Mac OS X|Macintosh/  then "macOS"
    when /Windows/             then "Windows"
    when /Linux/               then "Linux"
    end
  end
end
