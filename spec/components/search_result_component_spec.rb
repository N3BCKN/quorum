require "rails_helper"

RSpec.describe SearchResultComponent, type: :component do
  # ts_headline does NOT escape the body, so the snippet can carry attacker HTML
  # plus our control-char sentinels. highlighted_snippet must escape first, THEN
  # turn the sentinels into <mark> — never the other way around.
  describe "#highlighted_snippet (XSS-safe highlight)" do
    it "escapes body HTML and only emits our own <mark> tags" do
      snippet = "#{MessageSearch::START_SEL}<script>alert(1)</script>#{MessageSearch::STOP_SEL} & done"
      # search_snippet is a dynamic selected attribute, not a defined method, so a
      # plain (non-verifying) double stands in for the row here.
      message = double("MessageRow", search_snippet: snippet)
      component = described_class.new(message: message, author_name: "x", context: nil)

      html = component.highlighted_snippet

      expect(html).to include('<mark class="bg-accent-tint text-text rounded px-0.5">')
      expect(html).to include("</mark>")
      expect(html).to include("&lt;script&gt;alert(1)&lt;/script&gt;")
      expect(html).to include("&amp; done")
      expect(html).not_to include("<script>")
    end
  end
end
