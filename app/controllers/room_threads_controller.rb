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
    @panel = ThreadPanel.new(root: @root, viewer: current_account).call
    @viewer_can_moderate = allowed_to?(:moderate?, @room)
    render layout: false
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
