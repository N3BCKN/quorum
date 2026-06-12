# One row in the "API tokens" list: the token's label, its plaintext prefix
# (e.g. "qrm_abc123…" — never the full token, which is unrecoverable), scopes, last
# use, creation date, expiry, and a status badge. Active tokens get a Revoke button;
# revoked/expired rows show the badge only.
class Settings::ApiTokenRowComponent < ApplicationComponent
  def initialize(token:)
    @token = token
  end

  def status_badge
    case @token.status
    when :active
      { label: "Active",  classes: "bg-accent-tint text-accent", dot: "bg-accent" }
    when :expired
      { label: "Expired", classes: "bg-bg border border-border text-text-2", dot: nil }
    when :revoked
      { label: "Revoked", classes: "bg-dnd/10 text-dnd", dot: nil }
    end
  end

  def last_used_label
    return "Never used" if @token.last_used_at.blank?

    "Last used #{helpers.time_ago_in_words(@token.last_used_at)} ago"
  end

  def created_label
    "Created #{@token.created_at.strftime('%b %-d, %Y').squeeze(' ')}"
  end

  def expiry_label
    return "Never expires" if @token.expires_at.blank?

    verb = @token.expired? ? "Expired" : "Expires"
    "#{verb} #{@token.expires_at.strftime('%b %-d, %Y').squeeze(' ')}"
  end

  def revocable? = @token.active?
end
