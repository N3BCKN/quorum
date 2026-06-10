require "rails_helper"

# Document attachment SERVING. The main risk surface of this feature: documents
# must (a) be served download-only — forced attachment disposition + octet-stream
# + nosniff, so a stored text/html "document" can never render/execute as a script
# from the app origin — and (b) be gated by the SAME #show? rule that authorizes
# reading the container (RoomPolicy / ConversationPolicy): no access → no bytes.
RSpec.describe "Message documents", type: :request do
  let(:owner)     { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:member)    { Account.create!(account_name: "member", email: "member@example.com", password: "password123") }
  let(:outsider)  { Account.create!(account_name: "outsider", email: "outsider@example.com", password: "password123") }
  let(:channel)   { Channel.create!(name: "General", owner: owner) }
  let(:room)      { channel.rooms.create!(name: "Open") }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  # Attach a stored blob directly to a saved message (bypasses message validation
  # on purpose) so we can prove the SERVING guarantee independently of the upload
  # allowlist — even a text/html blob must come back inert.
  def message_with_document(content_type:, filename:, bytes: "x")
    message = room.messages.create!(author: member, body: "see attached")
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new(bytes), filename: filename, content_type: content_type
    )
    # Create the attachment row directly (bypassing the message's upload allowlist)
    # so the SERVING guarantee is proven independently of validation — even a blob
    # that should never have been stored must come back inert.
    attachment = ActiveStorage::Attachment.create!(name: "documents", record: message, blob: blob)
    [ message, attachment ]
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: member, display_name: "Member", role: :member)
  end

  describe "a member with room access" do
    it "downloads the file forced as an attachment, octet-stream, nosniff" do
      message, attachment = message_with_document(content_type: "application/pdf", filename: "report.pdf", bytes: "%PDF-1.4 hello")
      sign_in(member)

      get message_document_path(message, attachment.id)

      expect(response).to have_http_status(:ok)
      expect(response.headers["Content-Type"]).to eq("application/octet-stream")
      expect(response.headers["Content-Disposition"]).to start_with("attachment")
      expect(response.headers["X-Content-Type-Options"]).to eq("nosniff")
      expect(response.body).to eq("%PDF-1.4 hello")
    end

    it "never serves a text/html document as executable HTML" do
      message, attachment = message_with_document(
        content_type: "text/html", filename: "page.html", bytes: "<script>alert(1)</script>"
      )
      sign_in(member)

      get message_document_path(message, attachment.id)

      expect(response.headers["Content-Type"]).to eq("application/octet-stream")
      expect(response.headers["Content-Disposition"]).to start_with("attachment")
      expect(response.headers["X-Content-Type-Options"]).to eq("nosniff")
    end
  end

  describe "an account without room access" do
    it "is denied the file (redirect, no bytes)" do
      message, attachment = message_with_document(content_type: "application/pdf", filename: "report.pdf")
      sign_in(outsider)

      get message_document_path(message, attachment.id)

      expect(response).to have_http_status(:redirect)
      expect(response.headers["Content-Type"]).not_to eq("application/octet-stream")
    end
  end
end
