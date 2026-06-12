# "Files & resources" — a read-only library of one Room's message attachments
# (images + documents, with a separate audio tab). NOT a new file system: it
# projects existing Active Storage attachments off the messages table, served
# through the same authorizing controllers as the chat (message_image_path /
# message_document_path / message_voice_note_path). No upload, no delete here.
class RoomFilesController < ApplicationController
  layout "shell"

  before_action :set_channel
  before_action :set_room

  # A denied view collapses to the same neutral 404 as the room itself, so the page
  # never reveals a room (or its files) the viewer can't access — mirrors RoomsController.
  rescue_from ActiveRecord::RecordNotFound, with: :room_record_not_found
  rescue_from ActionPolicy::Unauthorized,  with: :room_unauthorized

  def show
    # The WHOLE security boundary: the exact same gate as entering the room (active,
    # non-banned membership clearing the room's min_role). Whoever can't see the room
    # can't see its files.
    authorize! @room, to: :show?
    load_sidebar

    @page = RoomFilesPage.new(
      room: @room, filter: params[:type],
      before_time: params[:before_time], before_id: params[:before_id]
    ).call

    # html = full page (first paint / filter switch via the turbo-frame); turbo_stream
    # = the next older keyset page appended on scroll. Mirrors MessagesController#index.
    respond_to do |format|
      format.html
      format.turbo_stream
    end
  end

  private

  def room_record_not_found(_error)
    if @channel
      render_resource_not_found(context: :room, channel: accessible_channel(@channel))
    else
      render_resource_not_found(context: :channel)
    end
  end

  def room_unauthorized(_error)
    render_resource_not_found(context: :room, channel: accessible_channel(@channel))
  end

  def set_channel
    @channel = Channel.find_by!(slug: params[:channel_id])
  end

  def set_room
    @room = @channel.rooms.find_by!(slug: params[:room_id])
  end

  # Same rail/sidebar data as RoomsController#show so the page renders inside the
  # identical shell (channel rail + this channel's rooms + nav unread badges).
  def load_sidebar
    @channels = RailChannels.for(current_account, current: @channel)
    @rooms = authorized_scope(@channel.rooms, scope_options: { channel: @channel })
    @unread = NavUnread.build(account: current_account, channels: @channels,
                              rooms: @rooms, conversations: current_account.conversations)
  end
end
