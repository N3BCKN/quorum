class AccountAvatarsController < ApplicationController
  # Active Storage's own blob/representation URLs are bearer-access — anyone
  # holding the URL can fetch the file. Gate avatar access behind
  # AccountPolicy#avatar? (any signed-in account), then redirect to the
  # short-lived storage URL. Same pattern as MessageImagesController.
  def show
    account = Account.find(params[:account_id])
    authorize! account, to: :avatar?
    raise ActiveRecord::RecordNotFound unless account.avatar.attached?

    target = params[:variant] == "thumb" ? account.avatar.variant(:thumb) : account.avatar
    redirect_to url_for(target), allow_other_host: true
  end
end
