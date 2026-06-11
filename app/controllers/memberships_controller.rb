class MembershipsController < ApplicationController
  layout "plain"

  before_action :set_channel

  # Full channel roster for the "See all members" slide-in panel (turbo-frame).
  # Roster visibility is member-only (presence?), the same gate as PresenceChannel
  # — NOT show?, which would leak a public channel's roster to non-members. The
  # full active roster is loaded so the client-side name filter works; sorted in
  # Ruby by effective presence (online → away → dnd → offline) using one batched
  # Redis lookup. Keyset pagination is future work if channels grow large.
  def index
    authorize! @channel, to: :presence?

    members = @channel.memberships.status_active.includes(account: :avatar_attachment).to_a
    @online_ids = Presence.online_ids(members.map(&:account_id))
    @members = members.sort_by do |m|
      [ Presence.rank(user_status: m.account.status, online: @online_ids.include?(m.account_id)),
        m.display_name.downcase ]
    end
  end

  # Join a (public) channel.
  def create
    authorize! @channel, to: :show?
    service = JoinChannel.new(account: current_account, channel: @channel)

    if service.call
      redirect_to @channel, notice: "You joined ##{@channel.name}."
    else
      redirect_to @channel, alert: service.error
    end
  end

  # Edit one's own per-channel display_name.
  def update
    @membership = @channel.memberships.find(params[:id])
    authorize! @membership

    if @membership.update(membership_params)
      redirect_to @channel, notice: "Display name updated."
    else
      redirect_to @channel, alert: @membership.errors.full_messages.to_sentence
    end
  end

  # Leave the channel — destroy one's OWN active membership (owner can't leave;
  # MembershipPolicy#destroy? enforces both). Drives the limit's escape hatch.
  def destroy
    @membership = @channel.memberships.find(params[:id])
    authorize! @membership

    @membership.destroy
    @channels = RailChannels.for(current_account)
    @unread = NavUnread.build(account: current_account, channels: @channels)

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to channels_path, notice: "You left ##{@channel.name}." }
    end
  end

  private

  def set_channel
    @channel = Channel.find_by!(slug: params[:channel_id])
  end

  def membership_params
    params.require(:membership).permit(:display_name)
  end
end
