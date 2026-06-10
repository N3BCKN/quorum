class MessageDocumentsController < ApplicationController
  # Document attachments are served DOWNLOAD-ONLY. Active Storage's own blob URLs
  # are bearer-access AND would serve user content from the app origin with the
  # stored content-type — a text/html "document" could then execute as a script.
  # Two defenses here: (1) gate on the messageable's own #show? rule (RoomPolicy /
  # ConversationPolicy — same rule that authorizes reading the container), and
  # (2) stream the bytes through the app with a forced attachment disposition,
  # application/octet-stream, and nosniff, so nothing ever renders inline.
  def show
    message = Message.kept.find(params[:message_id])
    messageable = message.messageable
    raise ActiveRecord::RecordNotFound unless messageable.is_a?(Room) || messageable.is_a?(Conversation)

    authorize! messageable, to: :show?

    attachment = ActiveStorage::Attachment.find_by!(id: params[:id], record: message, name: "documents")
    blob = attachment.blob

    # Stream the bytes chunk-by-chunk (never buffer the whole ≤25 MB blob into a
    # Ruby string, unlike blob.download with no block) while still forcing
    # octet-stream + attachment + nosniff, so the file can never render/execute
    # inline from the app origin. The enumerator pulls from the storage service
    # lazily as the server writes the response — no Live thread (which would lose
    # the request-scoped Current used by authorization above).
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Content-Type"] = "application/octet-stream"
    response.headers["Content-Disposition"] =
      ActionDispatch::Http::ContentDisposition.format(disposition: "attachment", filename: blob.filename.sanitized.to_s)
    response.headers["Content-Length"] = blob.byte_size.to_s

    self.response_body = Enumerator.new do |yielder|
      blob.download { |chunk| yielder << chunk }
    end
  end
end
