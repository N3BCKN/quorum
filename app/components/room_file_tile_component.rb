# One tile in the "Files & resources" library: a single attachment (image, document,
# or voice note) belonging to a room message. Read-only — it renders an EXISTING
# attachment and links back to its message; it never uploads or deletes.
#
# The whole tile jumps to the source message in the chat (the existing deep-link:
# channel_room_path(..., message_id:) → messages_controller scroll-to + flash). A
# corner action gives the type-appropriate affordance on top: images open the shared
# lightbox; documents and voice notes download through their authorizing controllers.
class RoomFileTileComponent < ApplicationComponent
  def initialize(message:, attachment:, kind:, channel:, room:, author_name:)
    @message = message
    @attachment = attachment
    @kind = kind            # :image | :document | :audio
    @channel = channel
    @room = room
    @author_name = author_name
  end

  private

  attr_reader :kind, :author_name

  def image?    = @kind == :image
  def document? = @kind == :document
  def audio?    = @kind == :audio

  # Deep link to the source message in the room timeline (scroll-to + flash handled
  # by messages_controller via the message_id param — no new JS).
  def jump_path
    helpers.channel_room_path(@channel, @room, message_id: @message.id)
  end

  def filename
    @attachment.filename.to_s
  end

  def posted_at
    @message.created_at.strftime("%b %-d, %Y")
  end

  def human_size
    helpers.number_to_human_size(@attachment.blob.byte_size)
  end

  # Served through the authorizing MessageImages controller (variant for everything
  # except GIFs, which are served as the original — same rule as the message row).
  def image_src
    if Message.serve_original?(@attachment.blob.content_type)
      helpers.message_image_path(@message, @attachment.id)
    else
      helpers.message_image_path(@message, @attachment.id, variant: "display")
    end
  end

  def document_download_path
    helpers.message_document_path(@message, @attachment.id)
  end

  def voice_note_download_path
    helpers.message_voice_note_path(@message)
  end

  def badge
    Message.document_badge(@attachment.blob.content_type)
  end
end
