require "rails_helper"

RSpec.describe Presence do
  # The required rule: user-set status overrides technical presence. This is pure
  # (no Redis), so it is tested directly.
  describe ".effective_status" do
    context "user-set dnd / away show through a live connection" do
      it "keeps dnd even when connected" do
        expect(described_class.effective_status(user_status: "dnd", online: true)).to eq("dnd")
      end

      it "keeps dnd when not connected" do
        expect(described_class.effective_status(user_status: "dnd", online: false)).to eq("dnd")
      end

      it "keeps away even when connected" do
        expect(described_class.effective_status(user_status: "away", online: true)).to eq("away")
      end
    end

    context "user-set offline hides presence (invisible)" do
      it "shows offline even when technically connected" do
        expect(described_class.effective_status(user_status: "offline", online: true)).to eq("offline")
      end
    end

    context "user-set online defers to the technical signal" do
      it "is online when connected" do
        expect(described_class.effective_status(user_status: "online", online: true)).to eq("online")
      end

      it "is offline when not connected" do
        expect(described_class.effective_status(user_status: "online", online: false)).to eq("offline")
      end
    end

    it "accepts a symbol user_status" do
      expect(described_class.effective_status(user_status: :dnd, online: true)).to eq("dnd")
    end
  end
end
