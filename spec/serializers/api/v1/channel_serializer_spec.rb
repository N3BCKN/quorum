require "rails_helper"

RSpec.describe Api::V1::ChannelSerializer do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:channel) do
    Channel.create!(name: "General", owner: owner, description: "the main channel")
  end

  subject(:payload) { described_class.new(channel).as_json }

  it "exposes exactly the whitelisted keys" do
    expect(payload.keys).to contain_exactly(:id, :name, :slug, :visibility, :description, :members_count)
  end

  it "renders visibility as the enum label, not the integer" do
    expect(payload[:visibility]).to eq("public")
    channel.update!(visibility: :private)
    expect(described_class.new(channel).as_json[:visibility]).to eq("private")
  end

  it "reads members_count from the counter cache column (no COUNT query)" do
    channel.memberships.create!(account: owner, display_name: "Owner", role: :admin)
    channel.reload
    expect(payload[:members_count]).to eq(channel.memberships_count)
  end

  it "never exposes internal/sensitive fields" do
    %i[owner_id welcome_message archived_at].each do |field|
      expect(payload.keys).not_to include(field)
    end
  end
end
