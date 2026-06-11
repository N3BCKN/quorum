class ChannelsController < ApplicationController
  MEMBERS_PER_PAGE = 50

  # The channel page renders the full app shell; the workspace picker (index) uses
  # the full-bleed "plain" layout; new/edit keep the default centered layout.
  layout -> do
    case action_name
    when "show"  then "shell"
    when "index" then "plain"
    end
  end

  before_action :set_channel, only: [ :show ]
  # Email-trust gate: an account with an unconfirmed email may browse but not create
  # a channel (a persistent, outward-facing space). SOFT policy — see Authentication.
  before_action :require_confirmed_email, only: [ :create ]

  # A missing channel OR a denied view both resolve to the same neutral 404 so the
  # response never reveals whether a private channel exists (anti-enumeration).
  # set_channel runs only for :show, so any RecordNotFound here is a missing channel.
  rescue_from ActiveRecord::RecordNotFound, with: :channel_not_found
  rescue_from ActionPolicy::Unauthorized,  with: :channel_unauthorized

  # index authorizes via scope, not authorize! — opt out of the authorize! check
  # but require that the scope was applied.
  skip_verify_authorized only: :index
  verify_authorized_scoped only: :index

  def index
    @channels = authorized_scope(Channel.all).order(:name)
    if params[:q].present?
      @channels = @channels.where("name ILIKE ?", "%#{Channel.sanitize_sql_like(params[:q])}%")
    end
    # Archived workspaces are excluded from the active scope above; surface the
    # owner's own archived channels here so they can be found and restored.
    @archived_channels = Channel.archived.where(owner_id: current_account.id).order(:name)
  end

  def show
    authorize! @channel

    # Keyset (cursor) pagination on the member list; total comes from the counter
    # cache, never COUNT(*) on the hot path (scalability rules).
    scope = @channel.memberships.includes(account: :avatar_attachment).order(:id)
    scope = scope.where("memberships.id > ?", params[:after].to_i) if params[:after].present?
    @memberships = scope.limit(MEMBERS_PER_PAGE).to_a
    @next_cursor = @memberships.last.id if @memberships.size == MEMBERS_PER_PAGE
    @members_count = @channel.memberships_count
    # Only an ACTIVE membership counts — a banned account is treated as a
    # non-member (no roster, sees the join/invite state).
    @current_membership = @channel.memberships.status_active.find_by(account_id: current_account.id)

    # Shell data: the rail's bounded channel set (this channel always included) and
    # the rooms the current account's rank can enter in this channel.
    @channels = RailChannels.for(current_account, current: @channel)
    @rooms = authorized_scope(@channel.rooms, scope_options: { channel: @channel })
    # Nav unread badges: rail per-channel + room per-room + the DM-icon total
    # (conversations drive the DM badge that lives on the rail of every page).
    @unread = NavUnread.build(account: current_account, channels: @channels,
                              rooms: @rooms, conversations: current_account.conversations)
  end

  def new
    authorize! Channel, to: :create?, with: ChannelPolicy
    @channel = Channel.new
  end

  def create
    authorize! Channel, to: :create?, with: ChannelPolicy
    service = CreateChannel.new(account: current_account, attributes: channel_params)

    if service.call
      redirect_to service.channel, notice: "Channel created."
    else
      @channel = service.channel
      flash.now[:alert] = service.error if service.error.present?
      render :new, status: :unprocessable_entity
    end
  end

  private

  def channel_not_found(_error)
    render_resource_not_found(context: :channel)
  end

  def channel_unauthorized(error)
    # Only viewing a channel is neutralised; create/new keep the default deny.
    return deny_authorization(error) unless action_name == "show"

    render_resource_not_found(context: :channel)
  end

  def set_channel
    @channel = Channel.find_by!(slug: params[:id])
  end

  def channel_params
    params.require(:channel).permit(:name, :visibility)
  end
end
