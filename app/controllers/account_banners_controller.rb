class AccountBannersController < ApplicationController
  # Same bearer-free pattern as AccountAvatarsController: Active Storage's own
  # blob URLs are bearer-access, so gate the banner behind AccountPolicy#banner?
  # (own record or shared active channel), then redirect to the storage URL.
  def show
    account = Account.from_param!(params[:account_id])
    authorize! account, to: :banner?
    raise ActiveRecord::RecordNotFound unless account.banner.attached?

    # `attached?` only checks the DB row; the blob FILE may be missing (storage
    # cleared in dev). 404 cleanly rather than redirect to a URL that 500s inside
    # Active Storage, so the .cover fallback shows instead.
    blob = account.banner.blob
    raise ActiveRecord::RecordNotFound unless blob.service.exist?(blob.key)

    redirect_to url_for(account.banner.variant(:display)), allow_other_host: true
  end
end
