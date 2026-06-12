# The settings sub-navigation (its own column, distinct from the global workspace
# nav which is wired in at integration). `active` is the current section key.
class Settings::SidebarComponent < ApplicationComponent
  ITEMS = [
    { key: :profile,       group: "Account",     label: "Profile & account",  path: :settings_profile_path },
    { key: :password,      group: "Account",     label: "Password & security", path: :settings_password_path },
    { key: :two_factor,    group: "Account",     label: "Two-factor auth",    path: :settings_two_factor_path },
    { key: :sessions,      group: "Account",     label: "Active sessions",    path: :settings_sessions_path },
    { key: :api_tokens,    group: "Account",     label: "API tokens",         path: :settings_api_tokens_path },
    { key: :notifications, group: "Preferences", label: "Notifications",      path: :settings_notifications_path },
    { key: :appearance,    group: "Preferences", label: "Appearance & theme", path: :settings_appearance_path },
    { key: :identities,    group: "Preferences", label: "Connected accounts", path: :settings_identities_path },
    { key: :blocked_users, group: "Preferences", label: "Blocked users",      path: :settings_blocked_users_path }
  ].freeze

  def initialize(active:)
    @active = active
  end

  def groups
    ITEMS.group_by { |item| item[:group] }
  end

  def active?(item)
    item[:key] == @active
  end

  def item_classes(item)
    base = "flex items-center gap-3 px-2.5 h-9 rounded-lg text-[14px] t-fast"
    if active?(item)
      "#{base} bg-accent-tint text-accent font-semibold"
    else
      "#{base} text-text-2 hover:bg-bg hover:text-text press"
    end
  end
end
