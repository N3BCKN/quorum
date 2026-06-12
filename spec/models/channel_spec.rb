require "rails_helper"

RSpec.describe Channel, type: :model do
  let(:owner) { Account.create!(email: "owner@example.com", password: "password123") }

  describe "#to_param" do
    it "returns the slug so URLs address the channel by slug, not the id" do
      channel = Channel.create!(name: "Northbridge Capital", owner: owner)
      expect(channel.to_param).to eq("northbridge-capital")
      expect(channel.to_param).not_to eq(channel.id.to_s)
    end
  end

  describe "description validation" do
    it "accepts a description up to 500 characters" do
      channel = Channel.new(name: "General", owner: owner, description: "a" * 500)
      expect(channel).to be_valid
    end

    it "rejects a description over 500 characters" do
      channel = Channel.new(name: "General", owner: owner, description: "a" * 501)
      expect(channel).not_to be_valid
      expect(channel.errors[:description]).to be_present
    end

    it "allows a blank description" do
      channel = Channel.new(name: "General", owner: owner, description: "")
      expect(channel).to be_valid
    end
  end

  describe "welcome_message validation" do
    it "accepts a welcome message up to 2000 characters" do
      channel = Channel.new(name: "General", owner: owner, welcome_message: "a" * 2000)
      expect(channel).to be_valid
    end

    it "rejects a welcome message over 2000 characters" do
      channel = Channel.new(name: "General", owner: owner, welcome_message: "a" * 2001)
      expect(channel).not_to be_valid
      expect(channel.errors[:welcome_message]).to be_present
    end

    it "allows a blank welcome message (disabled)" do
      channel = Channel.new(name: "General", owner: owner, welcome_message: "")
      expect(channel).to be_valid
    end
  end

  describe "avatar validation" do
    let(:channel) { Channel.new(name: "General", owner: owner) }

    # Attach a blob with chosen metadata without writing real bytes — mirrors the
    # Account/Message image spec helper.
    def attach_blob(record, content_type:, byte_size: 1.kilobyte, filename: "a.png")
      blob = ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new("x"), filename: filename, content_type: content_type
      )
      blob.update_columns(byte_size: byte_size)
      record.avatar.attach(blob)
    end

    it "accepts a valid image" do
      attach_blob(channel, content_type: "image/png")
      expect(channel).to be_valid
    end

    it "rejects a non-image attachment" do
      attach_blob(channel, content_type: "application/pdf", filename: "doc.pdf")
      expect(channel).not_to be_valid
      expect(channel.errors[:avatar]).to be_present
    end

    it "rejects an upload whose bytes are not an image even when declared image/png" do
      svg = %(<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"></svg>)
      tempfile = Tempfile.new(%w[evil .png]).tap { |f| f.binmode; f.write(svg); f.rewind }
      upload = ActionDispatch::Http::UploadedFile.new(
        tempfile: tempfile, filename: "evil.png", type: "image/png"
      )
      channel.avatar.attach(upload)

      expect(channel).not_to be_valid
      expect(channel.errors[:avatar]).to be_present
    ensure
      tempfile&.close!
    end

    it "rejects an avatar larger than 5 MB" do
      attach_blob(channel, content_type: "image/png", byte_size: 6.megabytes)
      expect(channel).not_to be_valid
      expect(channel.errors[:avatar]).to be_present
    end

    it "is valid with no avatar attached" do
      expect(channel).to be_valid
    end
  end

  describe "allow_bots" do
    it "defaults to true (bots allowed unless an admin/owner opts out)" do
      channel = Channel.create!(name: "Open", owner: owner)
      expect(channel.allow_bots?).to be(true)
    end
  end

  describe "archiving" do
    let!(:active)   { Channel.create!(name: "Active", owner: owner) }
    let!(:archived) { Channel.create!(name: "Archived", owner: owner).tap { |c| c.update!(archived_at: Time.current) } }

    it "reports archived? from archived_at" do
      expect(archived.archived?).to be(true)
      expect(active.archived?).to be(false)
    end

    it "mirrors archived? in read_only?" do
      expect(archived.read_only?).to be(true)
      expect(active.read_only?).to be(false)
    end

    it "partitions records with the active/archived scopes" do
      expect(Channel.active).to include(active)
      expect(Channel.active).not_to include(archived)
      expect(Channel.archived).to contain_exactly(archived)
    end
  end
end
