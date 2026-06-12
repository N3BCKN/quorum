require "rails_helper"

RSpec.describe ChannelWelcomeBannerComponent, type: :component do
  let(:owner)   { Account.create!(email: "owner@example.com", password: "password123") }
  let(:account) { Account.create!(email: "member@example.com", password: "password123") }
  let(:channel) { Channel.create!(name: "General", owner: owner, welcome_message: "Hi **team**") }
  let(:room)    { channel.rooms.create!(name: "Open") }
  let(:membership) { channel.memberships.create!(account: account, display_name: "Mem") }

  def component(**overrides)
    described_class.new(channel: channel, membership: membership, **overrides)
  end

  describe "visibility (render?)" do
    it "renders when the channel has a welcome message and the member hasn't been welcomed" do
      render_inline(component)
      expect(rendered_content).to include("Welcome to General")
    end

    it "does not render once the member has dismissed it (welcomed_at set)" do
      membership.update!(welcomed_at: Time.current)
      render_inline(component)
      expect(rendered_content).to be_blank
    end

    it "does not render when the channel has no welcome message" do
      channel.update!(welcome_message: nil)
      render_inline(component)
      expect(rendered_content).to be_blank
    end

    it "does not render without a membership (e.g. a non-member viewer)" do
      render_inline(described_class.new(channel: channel, membership: nil))
      expect(rendered_content).to be_blank
    end

    it "does not render for a banned membership (defense-in-depth)" do
      membership.update!(status: :banned)
      render_inline(component)
      expect(rendered_content).to be_blank
    end
  end

  describe "guidelines (pinned) link" do
    it "is shown only in a room context with pinned messages" do
      render_inline(component(room: room, pinned_count: 2))
      expect(rendered_content).to include("View channel guidelines")
      expect(rendered_content).to include("pinned-panel#toggle")
    end

    it "is hidden when the room has no pinned messages (no dead link)" do
      render_inline(component(room: room, pinned_count: 0))
      expect(rendered_content).not_to include("View channel guidelines")
    end

    it "is hidden on the channel landing (no room)" do
      render_inline(component(room: nil, pinned_count: 5))
      expect(rendered_content).not_to include("View channel guidelines")
    end
  end

  describe "markdown rendering / XSS" do
    it "renders Markdown through the safe pipeline and never emits raw HTML" do
      channel.update!(welcome_message: "Read the **rules** <script>alert(1)</script>")
      render_inline(component)

      expect(rendered_content).to include("<strong>rules</strong>")
      expect(rendered_content).not_to include("<script>")
    end
  end
end
