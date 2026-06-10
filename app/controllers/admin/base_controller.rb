# Channel-admin namespace. The whole namespace is gated to the channel owner or a
# channel admin via ChannelPolicy#manage? — never inline. Member-targeted actions
# additionally authorize the specific Membership (owner/ceiling/self rules).
class Admin::BaseController < ApplicationController
  layout "admin"

  before_action :set_channel
  before_action :authorize_admin

  private

  def set_channel
    @channel = Channel.find_by!(slug: params[:channel_id])
  end

  def authorize_admin
    authorize! @channel, to: :manage?, with: ChannelPolicy
  end
end
