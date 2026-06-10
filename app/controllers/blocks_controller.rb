class BlocksController < ApplicationController
  # Block / unblock another account. Always scoped to current_account.blocks_made,
  # so a request can only ever touch the signed-in account's OWN list (self-only is
  # structural — no foreign account_id is accepted as the owner).
  def create
    @account = Account.find(params[:blocked_account_id])
    authorize! @account, to: :block?

    # Idempotent: a double-submit (or re-block) is a no-op, not a 500. The unique
    # index is the source of truth — a concurrent double-block races past the find
    # and raises RecordNotUnique; the row still exists, so treat it as success.
    current_account.blocks_made.find_or_create_by!(blocked_account: @account)
    @blocked = true
    respond_to_toggle
  rescue ActiveRecord::RecordNotUnique
    @blocked = true
    respond_to_toggle
  end

  def destroy
    # block_path(account) keys on #to_param (handle, or id for handle-less accounts).
    @account = Account.from_param!(params[:id])
    authorize! @account, to: :unblock?

    current_account.blocks_made.where(blocked_account_id: @account.id).destroy_all
    @blocked = false
    # Re-render the settings list (if that's where the request came from) so the
    # empty state stays in sync after removing the last entry.
    @blocked_accounts = current_account.blocked_accounts.order(:account_name).includes(avatar_attachment: :blob)
    respond_to_toggle
  end

  private

  # The Turbo response flips the Block/Unblock toggle in place (hovercard / full
  # profile) AND removes the row from the settings list — whichever target exists
  # on the page that issued the request; Turbo skips the missing one.
  def respond_to_toggle
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_back fallback_location: settings_blocked_users_path }
    end
  end
end
