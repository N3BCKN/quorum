class RoomsController < ApplicationController
  layout "shell"

  before_action :set_channel
  before_action :set_room, only: [ :show, :edit, :update, :destroy ]

  # Missing room OR denied view → the same neutral 404. set_channel runs before
  # set_room, so a present @channel means the channel resolved and it's the room
  # that is missing; a nil @channel means the channel itself is missing.
  rescue_from ActiveRecord::RecordNotFound, with: :room_record_not_found
  rescue_from ActionPolicy::Unauthorized,  with: :room_unauthorized

  def show
    authorize! @room
    load_sidebar
    # A few members for the details panel; total from the counter cache.
    @members = @channel.memberships.includes(account: :avatar_attachment).order(:id).limit(10)
    @members_count = @channel.memberships_count
    # Bounded newest window; older history loads on scroll (keyset cursor).
    # `message_id` (from a search-result deep link) loads the window ending at that
    # message so the view lands on it; absent → newest window as before.
    @page = RoomMessagePage.new(room: @room, viewer: current_account, around_id: params[:message_id]).call
    # Pinned count for the header badge (kept-only, matches the Pinned panel). One COUNT.
    @pinned_count = @room.messages.joins(:pin).where(messages: { deleted_at: nil }).count
    # One indexed lookup (unique account_id, channel_id) for the welcome banner's
    # show/hide — reads welcomed_at off this row, no per-message query.
    @current_membership = @channel.memberships.status_active.find_by(account_id: current_account.id)
    # Entering the room marks it read (idempotent, background) — zeroes the badge.
    MarkReadJob.perform_later(current_account.id, "Room", @room.id)
    # THREADS-3: a search hit / email link to a thread REPLY opens the room with the
    # thread panel pre-opened on its root and scrolled to the reply. We validate the root
    # inside this room's roots (access already enforced by authorize! @room above) and hand
    # the panel its eager frame src; an unknown id simply leaves the panel closed.
    @open_thread_src = thread_panel_src
  end

  def new
    @room = @channel.rooms.build
    authorize! @room, to: :new?
    load_sidebar
  end

  def create
    @room = @channel.rooms.build(room_params)
    authorize! @room, to: :create?

    if @room.save
      redirect_to channel_room_path(@channel, @room), notice: "Room created."
    else
      load_sidebar
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    authorize! @room
    load_sidebar
  end

  def update
    authorize! @room

    if @room.update(room_params)
      redirect_to channel_room_path(@channel, @room), notice: "Room updated."
    else
      load_sidebar
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    authorize! @room
    @room.destroy
    redirect_to @channel, notice: "Room deleted."
  end

  def reorder
    authorize! @channel.rooms.build, to: :reorder?
    ReorderRooms.new(channel: @channel, ordered_ids: params[:room_ids]).call
    head :no_content
  end

  private

  # Eager thread-panel frame src for a deep link to a reply (open_thread_id = the root,
  # anchor_reply_id = the reply to flash). Returns nil unless the root is a real root
  # message in THIS room — so a forged/foreign id can never widen access past the room.
  def thread_panel_src
    root_id = params[:open_thread_id]
    return if root_id.blank?

    root = @room.messages.where(parent_message_id: nil).find_by(id: root_id)
    return unless root

    channel_room_message_thread_path(@channel, @room, root, anchor: params[:anchor_reply_id])
  end

  def room_record_not_found(_error)
    if @channel
      render_resource_not_found(context: :room, channel: accessible_channel(@channel))
    else
      render_resource_not_found(context: :channel)
    end
  end

  def room_unauthorized(error)
    # Only viewing a room is neutralised; create/update/destroy/reorder keep the
    # default deny.
    return deny_authorization(error) unless action_name == "show"

    render_resource_not_found(context: :room, channel: accessible_channel(@channel))
  end

  def set_channel
    @channel = Channel.find_by!(slug: params[:channel_id])
  end

  def set_room
    @room = @channel.rooms.find_by!(slug: params[:id])
  end

  # Shell data: the rail's bounded channel set (favorites + recents, the current
  # channel always included) and the rooms the current account may enter in this
  # channel (RoomPolicy scope). Role gating lives entirely in the policies.
  def load_sidebar
    @channels = RailChannels.for(current_account, current: @channel)
    @rooms = authorized_scope(@channel.rooms, scope_options: { channel: @channel })
    # Nav unread badges: rail per-channel + room per-room + the DM-icon total
    # (conversations drive the DM badge that lives on the rail of every page).
    @unread = NavUnread.build(account: current_account, channels: @channels,
                              rooms: @rooms, conversations: current_account.conversations)
  end

  def room_params
    permitted = params.require(:room).permit(:name, :min_role, :post_policy)
    permitted[:min_role] = nil if permitted[:min_role].blank? # blank = open room
    permitted.delete(:post_policy) if permitted[:post_policy].blank? # blank → keep DB default/current (NOT NULL)
    permitted
  end
end
