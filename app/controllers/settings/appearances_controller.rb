# Per-device color theme. The choice lives only in the `theme` cookie (read
# server-side by ApplicationHelper#current_theme so there's no FOUC). #show
# renders the picker; #update commits the chosen theme to the cookie when the
# user clicks "Save changes" — clicking a card alone only previews it client-side.
class Settings::AppearancesController < Settings::BaseController
  skip_verify_authorized # theme lives in a per-device cookie, no record to authorize

  def show
  end

  def update
    theme = params[:theme].to_s
    theme = "default" unless ApplicationHelper::THEMES.include?(theme)

    cookies.permanent[:theme] = {
      value: theme,
      same_site: :lax,
      secure: Rails.env.production?
    }

    redirect_to settings_appearance_path, notice: "Appearance saved."
  end
end
