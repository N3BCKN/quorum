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
    unless @account.can_unlink_identity?
      redirect_to settings_identities_path,
                  alert: "You can't disconnect your only sign-in method. " \
                         "Set a password or connect another account first."
      return
    end

    identity.destroy
    redirect_to settings_identities_path, notice: "Disconnected #{identity.provider.titleize}."
  end
end
