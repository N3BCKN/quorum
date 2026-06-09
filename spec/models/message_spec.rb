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
end
