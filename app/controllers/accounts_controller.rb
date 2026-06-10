class AccountsController < ApplicationController
  layout "shell"

  before_action :set_account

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

  def set_account
    @account = Account.find(params[:id])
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
