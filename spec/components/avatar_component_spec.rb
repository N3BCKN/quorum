require "rails_helper"

RSpec.describe AvatarComponent, type: :component do
  it "renders initials and no image when there is no avatar" do
    render_inline(described_class.new(name: "Amelia Ward", account: nil, classes: "w-10 h-10"))

    expect(rendered_content).to include("AW")
    expect(rendered_content).not_to include("<img")
  end

  it "renders initials beneath an image wired to the fallback controller when attached" do
    account = Account.create!(account_name: "amelia.ward", email: "a@example.com", password: "password123")
    account.avatar.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")),
                          filename: "avatar.png", content_type: "image/png")

    render_inline(described_class.new(name: "Amelia Ward", account: account, classes: "w-10 h-10"))

    # Initials are always present as the base, so a broken image degrades to them.
    expect(rendered_content).to include("AW")
    expect(rendered_content).to include("<img")
    expect(rendered_content).to include('data-controller="avatar-fallback"')
    expect(rendered_content).to include("avatar-fallback#hide") # data-action (the > is HTML-escaped)
  end

  it "cache-busts the image URL with the attachment's blob_id so a new upload gets a new URL" do
    account = Account.create!(account_name: "amelia.ward", email: "a@example.com", password: "password123")
    account.avatar.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")),
                          filename: "avatar.png", content_type: "image/png")

    render_inline(described_class.new(name: "Amelia Ward", account: account, classes: "w-10 h-10"))
    expect(rendered_content).to include("v=#{account.avatar.attachment.blob_id}")
    first_blob_id = account.avatar.attachment.blob_id

    # Re-uploading replaces the blob, so the version token — and thus the URL — changes.
    account.avatar.attach(io: File.open(Rails.root.join("spec/fixtures/files/avatar.png")),
                          filename: "avatar2.png", content_type: "image/png")
    render_inline(described_class.new(name: "Amelia Ward", account: account.reload, classes: "w-10 h-10"))
    expect(account.avatar.attachment.blob_id).not_to eq(first_blob_id)
    expect(rendered_content).to include("v=#{account.avatar.attachment.blob_id}")
  end
end
