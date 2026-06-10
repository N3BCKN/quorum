class AccountAvatarsController < ApplicationController
  # Active Storage's own blob/representation URLs are bearer-access — anyone
  # holding the URL can fetch the file. Gate avatar access behind
  # AccountPolicy#avatar? (any signed-in account), then redirect to the
  # short-lived storage URL. Same pattern as MessageImagesController.
  def show
    account = Account.from_param!(params[:account_id])
    authorize! account, to: :avatar?
    raise ActiveRecord::RecordNotFound unless account.avatar.attached?

    # `attached?` only checks the DB attachment row; the blob FILE can still be
    # missing (e.g. storage was cleared — it's gitignored in dev). Don't redirect to
    # a representation URL that would then 500 inside Active Storage — 404 cleanly so
    # the <img> fallback (avatar_fallback_controller) can swap in the initials.
    blob = account.avatar.blob
    raise ActiveRecord::RecordNotFound unless blob.service.exist?(blob.key)

    target = params[:variant] == "thumb" ? account.avatar.variant(:thumb) : account.avatar
    redirect_to url_for(target), allow_other_host: true
  end
end
