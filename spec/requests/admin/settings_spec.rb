require "rails_helper"

# The Settings tab: normal settings are owner-or-admin; the Danger zone is rendered
# only for the owner. These assert the rendered markup (the owner-only gating is the
# security-relevant part — the policy itself is unit-tested in channel_policy_spec).
RSpec.describe "Admin settings", type: :request do
  let(:owner) { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:admin) { Account.create!(account_name: "admin", email: "admin@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: admin, display_name: "Admin", role: :admin)
  end

  describe "GET show" do
    it "renders the danger zone with the rename field for the owner" do
      sign_in(owner)
      get channel_admin_settings_path(channel)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Danger zone")
      # The rename input must render (block content, not a dropped slot).
      expect(response.body).to include('name="channel[name]"')
      expect(response.body).to include("Archive channel")
    end

    it "keeps description, visibility and submit INSIDE the settings form even with an avatar attached" do
      # Regression: the "Remove photo" button_to is its own <form>; if it nests
      # inside the settings form_with, the browser closes the outer form early and
      # the fields below it are orphaned (Save submits nothing). With an avatar
      # attached the Remove form renders, so this is the case that used to break.
      blob = ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new("x"), filename: "a.png", content_type: "image/png"
      )
      channel.avatar.attach(blob)

      sign_in(owner)
      get channel_admin_settings_path(channel)

      doc = Nokogiri::HTML(response.body)
      form = doc.at_css("form#channel-settings-form")
      expect(form).to be_present
      expect(form.at_css('textarea[name="channel[description]"]')).to be_present
      expect(form.at_css('select[name="channel[visibility]"]')).to be_present
      expect(form.at_css('input[type="submit"]')).to be_present
      # The remove-photo form must NOT be nested inside the settings form.
      expect(form.css("form")).to be_empty
    end

    it "hides the danger zone from a non-owner admin (settings still editable)" do
      sign_in(admin)
      get channel_admin_settings_path(channel)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Channel identity") # normal settings present
      expect(response.body).not_to include("Danger zone")
      expect(response.body).not_to include("Archive channel")
    end
  end

  describe "PATCH update (normal settings)" do
    it "lets a non-owner admin update description and visibility" do
      sign_in(admin)
      patch channel_admin_settings_path(channel),
            params: { channel: { description: "Now with a description", visibility: "private" } }

      channel.reload
      expect(channel.description).to eq("Now with a description")
      expect(channel.visibility_private?).to be(true)
    end

    it "ignores a name change submitted through the settings form (rename is danger-zone-only)" do
      sign_in(admin)
      patch channel_admin_settings_path(channel),
            params: { channel: { name: "Hijacked", description: "x" } }

      expect(channel.reload.name).to eq("General")
    end
  end
end
