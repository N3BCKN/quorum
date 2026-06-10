module ApplicationHelper
  # Per-device color theme, read server-side from the `theme` cookie so the
  # `data-theme` attribute is present on the very first paint (no FOUC). The
  # theme_controller writes this cookie client-side on selection. Sanitised
  # against a whitelist: the value is interpolated into an HTML attribute, and
  # an unknown/missing cookie falls back to the untouched default look.
  THEMES = %w[default dim contrast].freeze

  def current_theme
    theme = cookies[:theme]
    THEMES.include?(theme) ? theme : "default"
  end

  # Initials for avatar/icon tiles, e.g. "Northbridge Capital" → "NC".
  # Defined here so both plain ERB views and ViewComponents (which delegate via
  # ApplicationComponent#initials_for) share one implementation.
  def initials_for(name)
    return "?" if name.blank?

    name.split.first(2).map { |word| word[0] }.join.upcase
  end

  # Cache-busting avatar URLs. The app-side avatar path is otherwise stable
  # (/accounts/:id/avatar?variant=thumb), so after a new blob is uploaded the
  # browser keeps serving the old image (or old 302) from cache until a hard
  # reload. The `v` token is the attachment's blob_id — it changes on every
  # upload (a new blob replaces the attachment row). `updated_at` is unreliable
  # here: an avatar-only save touches no column on the owner record.
  #
  # blob_id lives on the attachment row that `attached?` already loads, so this
  # needs no blob query — cheap enough for member-list rows.
  def account_avatar_src(account, variant: "thumb")
    account_avatar_path(account, variant:, v: account.avatar.attachment&.blob_id)
  end

  def channel_avatar_src(channel, variant: "thumb")
    channel_avatar_path(channel, variant:, v: channel.avatar.attachment&.blob_id)
  end

  # Cache-busting banner URL — same blob_id token rationale as account_avatar_src.
  def account_banner_src(account)
    account_banner_path(account, v: account.banner.attachment&.blob_id)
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
