require "rails_helper"

RSpec.describe ApplicationHelper, type: :helper do
  # current_theme is interpolated into the <html data-theme="…"> attribute, so it
  # must only ever emit a known token — never raw cookie input.
  describe "#current_theme" do
    it "returns the cookie value when it is a known theme" do
      allow(helper).to receive(:cookies).and_return({ theme: "dim" })
      expect(helper.current_theme).to eq("dim")

      allow(helper).to receive(:cookies).and_return({ theme: "contrast" })
      expect(helper.current_theme).to eq("contrast")
    end

    it "falls back to default for unknown or missing values" do
      allow(helper).to receive(:cookies).and_return({ theme: "\" onload=x" })
      expect(helper.current_theme).to eq("default")

      allow(helper).to receive(:cookies).and_return({})
      expect(helper.current_theme).to eq("default")
    end
  end
end
