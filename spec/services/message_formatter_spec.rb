require "rails_helper"

# MessageFormatter renders user-authored Markdown into display HTML. The body is
# untrusted, so the security-critical contract is that the OUTPUT is sanitized:
# no <script>, no javascript: links, no raw HTML, no on* handlers — while real
# Markdown still renders and @mentions keep working alongside it. These specs
# pin that contract (the main risk of this slice).
RSpec.describe MessageFormatter, type: :service do
  def render(body, **opts) = described_class.render(body, **opts)

  describe "XSS neutralisation (output is sanitized, input is not trusted)" do
    it "drops a <script> tag entirely" do
      html = render("<script>alert(1)</script> hello")
      expect(html).not_to include("<script")
      expect(html).not_to include("alert(1)</script")
      expect(html).to include("hello")
    end

    it "does not produce a javascript: link (left as inert text, never an anchor)" do
      html = render("[click](javascript:alert(1))")
      expect(html).not_to include("<a ") # no clickable link at all
      expect(html).not_to match(/href=["']\s*javascript/i)
    end

    it "strips raw inline HTML (img with an onerror handler)" do
      html = render(%(look <img src=x onerror="alert(1)"> here))
      expect(html).not_to include("<img")
      expect(html).not_to include("onerror")
    end

    it "strips a raw <iframe>" do
      html = render(%(<iframe src="https://evil.test"></iframe>))
      expect(html).not_to include("<iframe")
    end

    it "neutralises an anchor carrying an onclick handler" do
      html = render(%(<a href="https://ok.test" onclick="steal()">x</a>))
      expect(html).not_to include("onclick")
    end

    it "blanks a blank body" do
      expect(render("")).to eq("")
      expect(render(nil)).to eq("")
    end
  end

  describe "Markdown rendering" do
    it "renders bold and italic" do
      html = render("**bold** and _italic_")
      expect(html).to include("<strong>bold</strong>")
      expect(html).to include("<em>italic</em>")
    end

    it "renders unordered and ordered lists" do
      expect(render("- a\n- b")).to include("<ul>").and include("<li>a</li>")
      expect(render("1. one\n2. two")).to include("<ol>").and include("<li>one</li>")
    end

    it "renders a blockquote" do
      expect(render("> quoted")).to include("<blockquote>").and include("quoted")
    end

    it "renders inline code" do
      expect(render("use `bin/dev` now")).to include("<code>bin/dev</code>")
    end

    it "autolinks bare URLs with hardened rel/target" do
      html = render("see https://example.com")
      expect(html).to match(%r{<a [^>]*href="https://example\.com"})
      expect(html).to include('rel="noopener nofollow ugc"')
      expect(html).to include('target="_blank"')
    end
  end

  describe "fenced code blocks" do
    it "syntax-highlights known languages into a .highlight container" do
      html = render("```ruby\nputs 1\n```")
      expect(html).to include('<pre class="highlight">')
      expect(html).to include("<span") # Rouge tokens
    end

    it "escapes HTML metacharacters inside code (no tag injection)" do
      html = render("```\n<b>x</b> & y\n```")
      expect(html).to include("&lt;b&gt;").and include("&amp;")
      expect(html).not_to include("<b>x</b>")
    end

    it "leaves an unknown language as plain (escaped) code, not raw HTML" do
      html = render("```\n<script>evil</script>\n```")
      expect(html).to include("&lt;script&gt;")
      expect(html).not_to include("<script>evil")
    end
  end

  describe "@mentions alongside Markdown" do
    let(:account) { Account.create!(email: "alice@example.test", password: "password123", account_name: "alice") }
    let(:mentions) { { "alice" => account.id } }

    it "highlights an authorized mention even when wrapped in Markdown" do
      html = render("**@alice** hi", mentions: mentions)
      expect(html).to include("<strong>")
      expect(html).to include("<button")
      expect(html).to include(%(data-profile-card-url-param="/accounts/#{account.account_name}/card"))
      expect(html).to include(">@alice</button>")
    end

    it "leaves an unauthorized @handle as plain text" do
      html = render("@bob hello", mentions: mentions)
      expect(html).not_to include("<button")
      expect(html).to include("@bob")
    end

    it "does NOT turn an @handle inside a code span into a mention" do
      html = render("`@alice` literal", mentions: mentions)
      expect(html).to include("<code>@alice</code>")
      expect(html).not_to include("<button")
    end

    it "does NOT turn an @handle inside a fenced code block into a mention" do
      html = render("```\n@alice\n```", mentions: mentions)
      expect(html).not_to include("<button")
      expect(html).to include("@alice")
    end

    it "highlights a collective @here only when scope says so" do
      expect(render("ping @here", scope: "room")).to include(%(<span class="))
      expect(render("ping @here", scope: nil)).not_to include("<span")
    end
  end
end
