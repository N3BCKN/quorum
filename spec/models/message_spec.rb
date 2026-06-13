require "rails_helper"

RSpec.describe Message, type: :model do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:author)  { Account.create!(email: "author@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }
  let(:room)    { channel.rooms.create!(name: "Open") }

  def new_message(body: nil)
    room.messages.new(author: author, body: body)
  end

  # Attach a blob with a chosen content_type/byte_size without writing a big file:
  # the validations read the blob's metadata, not the bytes.
  def attach_blob(message, content_type:, byte_size: 1.kilobyte, filename: "img.png")
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("x"), filename: filename, content_type: content_type
    )
    blob.update_columns(byte_size: byte_size)
    message.images.attach(blob)
  end

  describe "body / image presence" do
    it "is invalid with neither body nor images" do
      message = new_message
      expect(message).not_to be_valid
      expect(message.errors[:base]).to be_present
    end

    it "is valid with body only" do
      expect(new_message(body: "hello")).to be_valid
    end

    it "is valid with an image only" do
      message = new_message
      attach_blob(message, content_type: "image/png")
      expect(message).to be_valid
    end
  end

  describe "image content type" do
    it "rejects a non-image attachment" do
      message = new_message(body: "x")
      attach_blob(message, content_type: "application/pdf", filename: "doc.pdf")
      expect(message).not_to be_valid
      expect(message.errors[:images]).to be_present
    end

    it "accepts every allowed image type" do
      %w[image/png image/jpeg image/gif image/webp].each do |type|
        message = new_message(body: "x")
        attach_blob(message, content_type: type)
        expect(message).to be_valid, "expected #{type} to be accepted"
      end
    end

    it "rejects an upload whose bytes are not an image even when declared image/png" do
      # Spoof: SVG/HTML payload uploaded with a forged image/png content type and
      # .png filename. Detection must use the real bytes (magic), not the claim.
      svg = %(<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"></svg>)
      tempfile = Tempfile.new(%w[evil .png]).tap { |f| f.binmode; f.write(svg); f.rewind }
      upload = ActionDispatch::Http::UploadedFile.new(
        tempfile: tempfile, filename: "evil.png", type: "image/png"
      )

      message = new_message(body: "x")
      message.images.attach(upload)

      expect(message).not_to be_valid
      expect(message.errors[:images]).to be_present
    ensure
      tempfile&.close!
    end
  end

  describe "image size" do
    it "rejects an image larger than 10 MB" do
      message = new_message(body: "x")
      attach_blob(message, content_type: "image/png", byte_size: 11.megabytes)
      expect(message).not_to be_valid
      expect(message.errors[:images]).to be_present
    end

    it "accepts an image at the 10 MB limit" do
      message = new_message(body: "x")
      attach_blob(message, content_type: "image/png", byte_size: 10.megabytes)
      expect(message).to be_valid
    end
  end

  # Attach a stored document blob with a chosen content_type/byte_size. With no
  # pending raw bytes, the validation falls back to the blob's (Active-Storage
  # magic-identified) content_type — exercises the allowlist + size rules.
  def attach_document_blob(message, content_type:, byte_size: 1.kilobyte, filename: "doc.pdf")
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("x"), filename: filename, content_type: content_type
    )
    blob.update_columns(byte_size: byte_size)
    message.documents.attach(blob)
  end

  # Attach raw bytes as a real upload so the validation reads the ACTUAL magic.
  def attach_document_upload(message, bytes, filename:, type:)
    tempfile = Tempfile.new(%w[upload .bin]).tap { |f| f.binmode; f.write(bytes); f.rewind }
    upload = ActionDispatch::Http::UploadedFile.new(tempfile: tempfile, filename: filename, type: type)
    message.documents.attach(upload)
    tempfile
  end

  describe "document presence" do
    it "is valid with a document only" do
      message = new_message
      attach_document_blob(message, content_type: "application/pdf")
      expect(message).to be_valid
    end
  end

  describe "document content type" do
    it "accepts every allowed document type (stored-blob fallback path)" do
      types = %w[
        application/pdf text/plain text/csv
        application/vnd.openxmlformats-officedocument.wordprocessingml.document
        application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
        application/vnd.openxmlformats-officedocument.presentationml.presentation
      ]
      types.each do |type|
        message = new_message(body: "x")
        attach_document_blob(message, content_type: type)
        expect(message).to be_valid, "expected #{type} to be accepted"
      end
    end

    it "accepts a real PDF detected from its bytes (magic), not the claim" do
      message = new_message(body: "x")
      tempfile = attach_document_upload(message, "%PDF-1.4\n%\xE2\xE3\xCF\xD3\n".b, filename: "report.pdf", type: "application/pdf")
      expect(message).to be_valid
    ensure
      tempfile&.close!
    end

    it "resolves a real ZIP container with an office extension to its OOXML type" do
      # .docx/.xlsx/.pptx are zip containers — pure magic reports application/zip,
      # which only upgrades to a document type when the filename carries an office
      # extension AND the bytes are genuinely a zip (PK signature).
      message = new_message(body: "x")
      tempfile = attach_document_upload(message, "PK\x03\x04#{"\x00" * 64}".b, filename: "sheet.xlsx", type: "application/octet-stream")
      expect(message).to be_valid
    ensure
      tempfile&.close!
    end

    it "rejects an HTML/script payload renamed .docx (magic, not extension)" do
      html = %(<!doctype html><script>alert(1)</script>)
      message = new_message(body: "x")
      tempfile = attach_document_upload(message, html, filename: "evil.docx", type: "application/vnd.openxmlformats-officedocument.wordprocessingml.document")
      expect(message).not_to be_valid
      expect(message.errors[:documents]).to be_present
    ensure
      tempfile&.close!
    end

    it "rejects a non-office binary renamed .pdf" do
      message = new_message(body: "x")
      tempfile = attach_document_upload(message, "MZ\x90\x00\x03".b, filename: "tool.pdf", type: "application/pdf")
      expect(message).not_to be_valid
      expect(message.errors[:documents]).to be_present
    ensure
      tempfile&.close!
    end
  end

  describe "document size" do
    it "rejects a document larger than 25 MB" do
      message = new_message(body: "x")
      attach_document_blob(message, content_type: "application/pdf", byte_size: 26.megabytes)
      expect(message).not_to be_valid
      expect(message.errors[:documents]).to be_present
    end

    it "accepts a document at the 25 MB limit" do
      message = new_message(body: "x")
      attach_document_blob(message, content_type: "application/pdf", byte_size: 25.megabytes)
      expect(message).to be_valid
    end
  end

  describe "document count" do
    it "rejects more than #{Message::MAX_DOCUMENTS_PER_MESSAGE} documents on one message" do
      message = new_message(body: "x")
      (Message::MAX_DOCUMENTS_PER_MESSAGE + 1).times do |i|
        attach_document_blob(message, content_type: "application/pdf", filename: "doc#{i}.pdf")
      end
      expect(message).not_to be_valid
      expect(message.errors[:documents]).to be_present
    end

    it "accepts documents at the per-message limit" do
      message = new_message(body: "x")
      Message::MAX_DOCUMENTS_PER_MESSAGE.times do |i|
        attach_document_blob(message, content_type: "application/pdf", filename: "doc#{i}.pdf")
      end
      expect(message).to be_valid
    end
  end

  describe ".document_kind" do
    it "maps each office type to its family and falls back to :file" do
      expect(Message.document_kind("application/pdf")).to eq(:pdf)
      expect(Message.document_kind("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")).to eq(:excel)
      expect(Message.document_kind("application/x-msdownload")).to eq(:file)
    end
  end

  describe ".serve_original?" do
    # GIF jest serwowany jako oryginał (animacja, brak przetwarzania klatek);
    # statyczne typy idą przez wariant :display. Render, job i kontroler opierają
    # decyzję na tym predykacie.
    it "is true for image/gif" do
      expect(Message.serve_original?("image/gif")).to be(true)
    end

    it "is false for the resized (variant) image types" do
      %w[image/png image/jpeg image/webp].each do |type|
        expect(Message.serve_original?(type)).to be(false), "expected #{type} to use the variant"
      end
    end
  end

  describe "soft delete" do
    it "sets deleted_at and drops out of the kept scope" do
      message = new_message(body: "x")
      message.save!
      message.soft_delete!

      expect(message.deleted?).to be(true)
      expect(room.messages.kept).not_to include(message)
    end
  end

  describe "associations" do
    it "is polymorphic over messageable and belongs to an author" do
      expect(Message.reflect_on_association(:messageable).options[:polymorphic]).to be(true)
      expect(Message.reflect_on_association(:author).options[:class_name]).to eq("Account")
    end
  end

  describe "thread replies (THREADS-1, flat / single-level)" do
    let(:root) { room.messages.create!(author: author, body: "root") }

    it "is valid as a reply to a root message in the same room" do
      reply = room.messages.new(author: author, body: "reply", parent_message: root)
      expect(reply).to be_valid
    end

    it "cannot reply to a reply (enforces single-level)" do
      reply = room.messages.create!(author: author, body: "reply", parent_message: root)
      nested = room.messages.new(author: author, body: "nested", parent_message: reply)

      expect(nested).not_to be_valid
      expect(nested.errors[:parent_message_id]).to be_present
    end

    it "rejects a parent in a different room (messageable mismatch)" do
      other_room = channel.rooms.create!(name: "Other")
      reply = other_room.messages.new(author: author, body: "reply", parent_message: root)

      expect(reply).not_to be_valid
      expect(reply.errors[:parent_message_id]).to be_present
    end

    it "cannot reply to a soft-deleted root" do
      root.soft_delete!
      reply = room.messages.new(author: author, body: "reply", parent_message: root)

      expect(reply).not_to be_valid
      expect(reply.errors[:parent_message_id]).to be_present
    end

    it "exposes replies through the has_many association" do
      reply = room.messages.create!(author: author, body: "reply", parent_message: root)
      expect(root.replies).to include(reply)
    end
  end
end
