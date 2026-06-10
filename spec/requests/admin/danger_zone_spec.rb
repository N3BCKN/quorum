require "rails_helper"

# Danger-zone critical operations are OWNER-ONLY and re-authenticated: the owner
# must re-enter their password AND type the channel name. These specs prove the
# server enforces both factors (UI confirm inputs are cosmetic) and that a
# non-owner admin cannot reach the operations at all.
RSpec.describe "Admin danger zone", type: :request do
  let(:owner)  { Account.create!(account_name: "owner", email: "owner@example.com", password: "password123") }
  let(:admin)  { Account.create!(account_name: "admin", email: "admin@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner) }

  def sign_in(account, password: "password123")
    post session_path, params: { email: account.email, password: password }
  end

  before do
    host! "example.com"
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.memberships.create!(account: admin, display_name: "Admin", role: :admin)
  end

  describe "archive (re-auth required)" do
    it "rejects a wrong password — channel stays active" do
      sign_in(owner)
      patch channel_admin_danger_zone_archive_path(channel),
            params: { confirm_password: "wrong", confirm_name: channel.name }

      expect(channel.reload.archived?).to be(false)
      expect(flash[:alert]).to match(/password/i)
    end

    it "rejects a wrong channel name — channel stays active" do
      sign_in(owner)
      patch channel_admin_danger_zone_archive_path(channel),
            params: { confirm_password: "password123", confirm_name: "nope" }

      expect(channel.reload.archived?).to be(false)
      expect(flash[:alert]).to match(/name/i)
    end

    it "archives when both password and name are correct" do
      sign_in(owner)
      patch channel_admin_danger_zone_archive_path(channel),
            params: { confirm_password: "password123", confirm_name: channel.name }

      expect(channel.reload.archived?).to be(true)
    end
  end

  describe "rename (re-auth required)" do
    it "renames when both factors are correct" do
      sign_in(owner)
      patch channel_admin_danger_zone_rename_path(channel),
            params: { confirm_password: "password123", confirm_name: channel.name, channel: { name: "Renamed" } }

      expect(channel.reload.name).to eq("Renamed")
    end

    it "does not rename with a wrong password" do
      sign_in(owner)
      patch channel_admin_danger_zone_rename_path(channel),
            params: { confirm_password: "wrong", confirm_name: channel.name, channel: { name: "Renamed" } }

      expect(channel.reload.name).to eq("General")
    end
  end

  describe "non-owner admin" do
    it "is denied archive even with the channel name typed and a valid own password" do
      sign_in(admin)
      patch channel_admin_danger_zone_archive_path(channel),
            params: { confirm_password: "password123", confirm_name: channel.name }

      expect(channel.reload.archived?).to be(false)
    end
  end

  describe "archived channel pages stay reachable (read-only banner renders)" do
    let!(:room) { channel.rooms.create!(name: "general") }

    before { channel.update!(archived_at: Time.current) }

    it "renders the channel show without error" do
      sign_in(owner)
      get channel_path(channel)
      expect(response).to have_http_status(:ok)
    end

    it "renders an archived room show without error (banner + read-only composer)" do
      sign_in(owner)
      get channel_room_path(channel, room)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("read-only")
    end
  end

  describe "unarchive (reversible, still re-authenticated)" do
    before { channel.update!(archived_at: Time.current) }

    it "restores when both factors are correct" do
      sign_in(owner)
      patch channel_admin_danger_zone_unarchive_path(channel),
            params: { confirm_password: "password123", confirm_name: channel.name }

      expect(channel.reload.archived?).to be(false)
    end
  end
end
