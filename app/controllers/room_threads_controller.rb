# Threads (THREADS-1) — the flat reply panel for a ROOT room message, and posting a
# reply into it. Both actions are keyed by the root :message_id.
#
# #show mirrors RoomPinnedMessagesController: read access is the same gate as entering
# the room (RoomPolicy#show?), rendered as a turbo-frame fragment (no shell layout).
# #create mirrors MessagesController#create verbatim — slash dispatch, authorize, then
# the SHARED CreateRoomMessage pipeline — so a reply is just a Message with a parent and
# inherits post_policy, sanitization and @-mentions. The only difference is the response:
# the reply is appended to the OPEN thread panel for the poster (not broadcast to the
# main timeline — that is phase 2).
class RoomThreadsController < ApplicationController
  before_action :set_channel
  before_action :set_room
  before_action :set_root

  # Same anti-flood cap as MessagesController#create (replies are messages too).
  rate_limit to: 30, within: 1.minute,
             by: -> { current_account&.id },
             with: -> { head :too_many_requests },
             store: Rails.application.config.x.rate_limit_store,
             only: :create

  # GET /channels/:channel_id/rooms/:room_id/messages/:message_id/thread
  def show
    # Room access IS the message boundary for a room (same gate as the Pinned panel).
    authorize! @room, to: :show?
    # `anchor` (a reply id from a search hit / email deep link): load the window ENDING at
    # that reply so it's on the page, and let ThreadPanel hand the reused messages_controller
    # the row to scroll to + flash (panel.anchor_dom_id). A stale/absent id resolves to nil
    # and falls back to the newest window.
    @panel = ThreadPanel.new(root: @root, viewer: current_account, around_id: params[:anchor]).call
    @viewer_can_moderate = allowed_to?(:moderate?, @room)
    # THREADS-3: opening the panel marks this thread read for the viewer (their "new
    # replies" dot is now caught up).
    mark_thread_read
    render layout: false
  end

  # GET /channels/:channel_id/rooms/:room_id/messages/:message_id/replies
  # Older-replies page (keyset cursor) for the open thread panel — the thread twin of
  # MessagesController#index. Responds with a Turbo Stream that prepends the batch above the
  # loaded replies and refreshes the cursor sentinel; the same messages_controller drives it.
  def index
    authorize! @room, to: :show?
    @panel = ThreadPanel.new(root: @root, viewer: current_account,
                             before_time: params[:before_time], before_id: params[:before_id]).call
    respond_to(&:turbo_stream)
  end

  # POST /channels/:channel_id/rooms/:room_id/messages/:message_id/replies
  def create
    # Built-in slash commands run through the SAME shared dispatcher as the main composer
    # and the API. A CONTENT command (/shrug, /me) supplies a transformed body + action
    # flag and posts normally (post_policy still applies); an ACTION/unknown command
    # creates NO message and short-circuits to an ephemeral, sender-only notice.
    result = SlashCommandDispatcher.call(body: reply_params[:body], account: current_account)
    case result.kind
    when :handled, :error
      return render_command_result(result)
    when :content
      @reply = build_reply(reply_params.merge(body: result.body, action: result.action))
    else # :passthrough
      @reply = build_reply(reply_params)
    end

    authorize! @reply, to: :create?

    if CreateRoomMessage.call(message: @reply, can_everyone: allowed_to?(:mention_everyone?, @room))
      # The pipeline bumped the root's replies_count via an atomic UPDATE; refresh the
      # in-memory row so the turbo_stream reads the denormalized counter (not a COUNT).
      @root.reload
      respond_to(&:turbo_stream)
    else
      respond_to do |format|
        format.turbo_stream { render :create, status: :unprocessable_entity }
      end
    end
  end

  private

  # Upsert the viewer's per-thread read marker to "now" (idempotent on the unique
  # (account_id, root_message_id) index — concurrent opens collapse to one row) and clear
  # their "new replies" dot live on their own signed stream, so an open room in another tab
  # updates too. The dot carries no content; the clear is viewer-private (THREADS-3).
  def mark_thread_read
    now = Time.current
    ThreadRead.upsert(
      { account_id: current_account.id, root_message_id: @root.id,
        last_read_at: now, created_at: now, updated_at: now },
      unique_by: %i[account_id root_message_id]
    )
    Turbo::StreamsChannel.broadcast_replace_to(
      "account:#{current_account.id}:unread",
      target: "thread_newdot_#{@root.id}",
      renderable: ThreadNewDotComponent.new(message: @root, new: false),
      layout: false
    )
  end

  def build_reply(attrs)
    @room.messages.new(attrs.merge(parent_message: @root, author: current_account))
  end

  # Ephemeral, sender-only feedback for an action/unknown command in the thread: reset
  # the THREAD composer and toast via the flash container. Gate on the room's show?
  # (read access, NOT post?) — an action command works even in a locked room, and this
  # also satisfies verify_authorized for this no-message branch.
  def render_command_result(result)
    authorize! @room, to: :show?
    flash.now[result.error ? :alert : :notice] = result.error || result.notice
    respond_to do |format|
      format.turbo_stream { render :command }
    end
  end

  def reply_params
    params.require(:message).permit(:body, :voice_note, images: [], documents: [])
  end

  def set_channel
    @channel = Channel.find_by!(slug: params[:channel_id])
  end

  def set_room
    @room = @channel.rooms.find_by!(slug: params[:room_id])
  end

  # The thread is keyed by its ROOT message (parent_message_id IS NULL). Looking it up
  # in the room scope keeps the row inside the same access boundary as the panel.
  def set_root
    @root = @room.messages.where(parent_message_id: nil).find(params[:message_id])
  end
end
