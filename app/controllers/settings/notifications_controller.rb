class Settings::NotificationsController < Settings::BaseController
  def show
    authorize! @account, to: :update_notifications?
  end

  def update
    authorize! @account, to: :update_notifications?

    # Unchecked checkboxes are simply absent from params, so fold over the known
    # keys and cast each to an explicit boolean.
    prefs = Account::NOTIFICATION_KEYS.index_with do |key|
      ActiveModel::Type::Boolean.new.cast(params.dig(:account, :notification_preferences, key))
    end

    @account.update!(notification_preferences: prefs)
    redirect_to settings_notifications_path, notice: "Notification preferences updated."
  end
end
