class MembershipsController < ApplicationController
  before_action :set_channel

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

  private

  def set_channel
    @channel = Channel.find(params[:channel_id])
  end

  def membership_params
    params.require(:membership).permit(:display_name)
  end
end
