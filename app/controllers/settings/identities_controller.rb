class Settings::IdentitiesController < Settings::BaseController
  # Linking is handled by the existing OAuth flow: when a signed-in account hits
  # POST /auth/:provider, OmniauthAuthenticator links the new Identity to it.
  def index
    authorize! @account, to: :manage_identities?
    @identities = @account.identities.order(:provider)
    @linked_providers = @identities.map(&:provider)
    @available_providers = OmniauthAuthenticator::SUPPORTED_PROVIDERS - @linked_providers
  end

  def destroy
    authorize! @account, to: :manage_identities?
    identity = @account.identities.find(params[:id])

    # CRITICAL: never let an account remove its last remaining sign-in method.
    # The check + delete must be atomic: two concurrent unlinks each reading
    # login_method_count == 2 would both pass a plain guard and leave the account
    # with zero methods (permanent lockout). Serialize them on the account row so
    # the second request re-reads the count *after* the first delete committed.
    destroyed = @account.with_lock do
      next false unless @account.can_unlink_identity?

      identity.destroy
      true
    end

    if destroyed
      redirect_to settings_identities_path, notice: "Disconnected #{identity.provider.titleize}."
    else
      redirect_to settings_identities_path,
                  alert: "You can't disconnect your only sign-in method. " \
                         "Set a password or connect another account first."
    end
  end
end
