class AccountsController < ApplicationController
  layout "shell"

  before_action :set_account

  # A profile is gated by AccountPolicy#show? (shared active channel), so it is
  # effectively private: a missing account AND a denied view both resolve to the
  # same neutral "User not found" 404 — viewing by handle never reveals whether
  # an account exists.
  rescue_from ActiveRecord::RecordNotFound, with: :account_not_found
  rescue_from ActionPolicy::Unauthorized,  with: :account_unauthorized

  # Read-only profile page. Operates on the GLOBAL identity (account_name); the
  # per-channel display_name appears only in the optional "In this channel"
  # section below. Visibility is gated by AccountPolicy#show? (shared channel).
  def show
    authorize! @account, to: :show?

    @shared_channels = shared_channels
    @context_membership = context_membership
    @can_dm = allowed_to?(:direct_message?, @account)
    @blocked = current_account.blocking?(@account)
    # Rail data for the shell (same scope the other shells use).
    @channels = authorized_scope(Channel.all).order(:name)
  end

  # Lightweight popover fragment fetched on click from a member row / message
  # author. Same authorization as the full page — authorize the card, not just
  # the page — so it reveals nothing the viewer couldn't already see.
  def card
    authorize! @account, to: :show?

    render ProfileCardComponent.new(
      account: @account,
      can_dm: allowed_to?(:direct_message?, @account),
      blocked: current_account.blocking?(@account),
      # Forward channel context (when opened from a member row) so the card's
      # "View full profile" link carries it through to the "In this channel"
      # section. nil → account_path omits the param.
      channel_id: params[:channel_id].presence
    ), layout: false
  end

  private

  def account_not_found(_error)
    account_error
  end

  def account_unauthorized(error)
    # show + card are the read paths; both neutralise to 404. (No write actions
    # exist here today, but guard anyway so a future one keeps the default deny.)
    return deny_authorization(error) unless action_name.in?(%w[show card])

    account_error
  end

  def account_error
    # The card is an XHR popover fragment — a bare 404 is enough; the opener
    # handles the empty response without a full-page render.
    return head :not_found if action_name == "card"

    render_resource_not_found(context: :user)
  end

  def set_account
    @account = Account.from_param!(params[:id])
  end

  # Only the channels the *viewer* also actively belongs to — never the viewed
  # account's full channel list. Mirrors AccountPolicy#shares_active_channel?'s
  # shape but lists rows; rides the memberships indexes.
  def shared_channels
    Channel.joins(:memberships)
           .where(memberships: { account_id: current_account.id, status: :active })
           .where(id: Membership.status_active.where(account_id: @account.id).select(:channel_id))
           .order(:name)
  end

  # The viewed account's Membership in the channel the profile was opened from —
  # but only when that channel is one the viewer shares (otherwise we'd leak a
  # display_name from a channel the viewer can't see). nil hides the section.
  def context_membership
    channel_id = params[:channel_id]
    return nil if channel_id.blank?
    return nil unless @shared_channels.any? { |c| c.id.to_s == channel_id.to_s }

    @account.memberships.status_active.find_by(channel_id: channel_id)
  end
end
