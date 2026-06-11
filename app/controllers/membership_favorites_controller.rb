# Favorite / unfavorite one's OWN membership (the per-user star). POST favorites,
# DELETE unfavorites. The toggle re-renders BOTH the popup row's star and the rail
# channel-list region (favoriting can change which channels the bounded rail shows).
class MembershipFavoritesController < ApplicationController
  before_action :set_membership

  def create  = toggle(Time.current)
  def destroy = toggle(nil)

  private

  # Scope the lookup to the caller's OWN memberships, so a foreign/again id 404s
  # (never reveals another account's membership). authorize! is belt-and-braces and
  # satisfies the verify_authorized after_action.
  def set_membership
    @membership = current_account.memberships.find(params[:membership_id])
    authorize! @membership, to: :favorite?
  end

  def toggle(value)
    @membership.update!(favorited_at: value)
    @channels = RailChannels.for(current_account)
    @unread = NavUnread.build(account: current_account, channels: @channels)

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_back fallback_location: root_path }
    end
  end
end
