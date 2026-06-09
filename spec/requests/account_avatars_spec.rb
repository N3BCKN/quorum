require "rails_helper"

# Regression guard: an avatar whose attachment row exists but whose blob FILE is
# missing (e.g. storage cleared) must 404 cleanly — not 500 — so the <img> fallback
# can swap in initials. A present blob still serves (redirect to the storage URL).
RSpec.describe "Account avatars", type: :request do
  let(:account) { Account.create!(account_name: "amelia.ward", email: "a@example.com", password: "password123") }

  def sign_in(a, password: "password123")
    post session_path, params: { email: a.email, password: password }
  end

  def attach_avatar!(a)
    a.avatar.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")),
                    filename: "avatar.png", content_type: "image/png")
  end

  before do
    host! "example.com"
    sign_in(account)
  end

  it "redirects to the storage URL when the avatar blob file exists" do
    attach_avatar!(account)

    get account_avatar_path(account, variant: "thumb")

    expect(response).to have_http_status(:found)
  end

  it "404s (not 500) when the attachment row exists but the blob file is missing" do
    attach_avatar!(account)
    blob = account.avatar.blob
    blob.service.delete(blob.key) # simulate cleared/orphaned storage; DB rows remain

    get account_avatar_path(account, variant: "thumb")

    expect(response).to have_http_status(:not_found)
  end
end
