# Renders a message's office-document attachments as download-only file cards.
# Shared by MessageComponent (rooms) and DmMessageComponent (DMs) so documents
# look identical in both. NEVER renders document contents inline — each card is a
# download link to the authorizing MessageDocuments controller (forced attachment
# disposition). Images are handled separately (thumbnail + lightbox).
class MessageDocumentsComponent < ApplicationComponent
  def initialize(message:)
    @message = message
  end

  def documents
    @message.documents
  end

  def path(doc)
    helpers.message_document_path(@message, doc.id)
  end

  def label(doc)
    helpers.number_to_human_size(doc.blob.byte_size)
  end

  def kind(doc)
    Message.document_kind(doc.blob.content_type)
  end

  # Short uppercase type tag for the file-card icon (PDF / DOCX-style). Keeps the
  # icon legible without an icon library.
  def badge(doc)
    case kind(doc)
    when :pdf then "PDF"
    when :word then "DOC"
    when :excel then "XLS"
    when :powerpoint then "PPT"
    when :csv then "CSV"
    when :text then "TXT"
    else "FILE"
    end
  end
end
