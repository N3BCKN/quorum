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

  before_action :set_channel, only: [ :show, :edit, :update, :destroy ]

  # index authorizes via scope, not authorize! — opt out of the authorize! check
  # but require that the scope was applied.
  skip_verify_authorized only: :index
  verify_authorized_scoped only: :index

  def index
    @channels = authorized_scope(Channel.all).order(:name)
    if params[:q].present?
      @channels = @channels.where("name ILIKE ?", "%#{Channel.sanitize_sql_like(params[:q])}%")
    end
  end

  def show
    authorize! @channel

    # Keyset (cursor) pagination on the member list; total comes from the counter
    # cache, never COUNT(*) on the hot path (scalability rules).
    scope = @channel.memberships.includes(:account).order(:id)
    scope = scope.where("memberships.id > ?", params[:after].to_i) if params[:after].present?
    @memberships = scope.limit(MEMBERS_PER_PAGE).to_a
    @next_cursor = @memberships.last.id if @memberships.size == MEMBERS_PER_PAGE
    @members_count = @channel.memberships_count
    # Only an ACTIVE membership counts — a banned account is treated as a
    # non-member (no roster, sees the join/invite state).
    @current_membership = @channel.memberships.status_active.find_by(account_id: current_account.id)

    # Shell data: channels for the rail and the rooms the current account's rank
    # can enter in this channel.
    @channels = authorized_scope(Channel.all).order(:name)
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
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    authorize! @channel
  end

  def update
    authorize! @channel

    if @channel.update(channel_params)
      redirect_to @channel, notice: "Channel updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    authorize! @channel
    @channel.destroy
    redirect_to channels_path, notice: "Channel deleted."
  end

  private

  def set_channel
    @channel = Channel.find(params[:id])
  end

  def channel_params
    params.require(:channel).permit(:name, :visibility)
  end
end
