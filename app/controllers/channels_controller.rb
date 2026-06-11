class ChannelsController < ApplicationController
  MEMBERS_PER_PAGE = 50
  POPULAR_LIMIT = 8
  SEARCH_LIMIT  = 10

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

  # index has no single authorization boundary to verify: "Your channels" is the
  # account's OWN membership data, and the catalogue (popular/search) is the
  # deliberately-public `visibility_public.active` set — NOT authorized_scope,
  # which would fold the account's own private channels into the public results.
  # So opt out of both the authorize! check and the scope requirement (mirrors
  # MyChannelsController, which renders the account's own data).
  skip_verify_authorized only: :index

  # Live-as-you-type catalogue search fires one trigram query per debounced
  # keystroke; cap it so a scripted client can't hammer the DB (mirrors
  # SearchesController). Keyed by account — normal browsing is far below the cap.
  rate_limit to: 60, within: 1.minute,
             by: -> { current_account&.id },
             with: -> { head :too_many_requests },
             store: Rails.application.config.x.rate_limit_store,
             only: :index

  def index
    # Cap the needle: no channel name is this long, so a longer term can only be a
    # pathological literal — bound it to avoid wasted DB work (defense in depth on
    # top of the per-account rate limit).
    @query = params[:q].to_s.strip.first(100)

    # "Your channels": the account's OWN active memberships — public AND private —
    # so a user can reach a private channel they belong to. Capped at 100 by
    # EnforcesChannelLimit, so loading all and ordering in Ruby is bounded.
    # Favorites first, then alphabetical (mirrors my_channels#show).
    @memberships = current_account.memberships.status_active
                                  .includes(channel: { avatar_attachment: :blob }).to_a
    @memberships.sort_by! { |m| [ m.favorited? ? 0 : 1, m.channel.name.downcase ] }
    joined_ids = @memberships.map(&:channel_id)

    if @query.present?
      needle = @query.downcase
      # Owned matches (public AND private) — filtered in memory from the already-
      # loaded, bounded membership set: no extra query, avatars already eager-loaded.
      @your_results = @memberships.map(&:channel).select { |c| c.name.downcase.include?(needle) }
      # The rest of the catalogue: matching PUBLIC channels the account hasn't
      # joined (deduped against owned), served by the GIN trigram index and capped.
      @catalog_results = Channel.visibility_public.active
                                .where.not(id: joined_ids)
                                .where("name ILIKE ?", "%#{Channel.sanitize_sql_like(@query)}%")
                                .order(memberships_count: :desc, name: :asc).limit(SEARCH_LIMIT)
    else
      # "Popular channels": busiest public+active channels, excluding ones the
      # account already belongs to (no duplicates with "Your channels").
      @popular = Channel.visibility_public.active
                        .where.not(id: joined_ids)
                        .order(memberships_count: :desc, name: :asc).limit(POPULAR_LIMIT)
    end

    # Live search swaps only the results frame — skip the page shell and the
    # archived-channels query on those (debounced, per-keystroke) requests.
    return render(partial: "channels/catalog_frame") if turbo_frame_request?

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
