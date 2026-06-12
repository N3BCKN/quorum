require "rails_helper"

# SlashCommandDispatcher is the send-time interception at the front of the message
# pipeline, shared by the room composer, the DM composer, and the JSON API. These
# specs pin the recognition rule and each command's outcome — the security-relevant
# guarantees (action commands touch only the actor; unknown commands persist nothing;
# /me text is sanitized at render) included.
RSpec.describe SlashCommandDispatcher do
  let(:account) { Account.create!(email: "amelia@example.com", password: "password123", account_name: "amelia", status: :online) }

  def call(body)
    described_class.call(body: body, account: account)
  end

  describe "content commands" do
    it "/shrug appends the kaomoji and creates a normal (non-action) message" do
      result = call("/shrug")

      expect(result.kind).to eq(:content)
      expect(result.action).to be(false)
      # The stored body is Markdown-escaped; it must RENDER to the canonical kaomoji.
      expect(MessageFormatter.render(result.body)).to include("¯\\_(ツ)_/¯")
    end

    it "/shrug with text keeps the text before the kaomoji" do
      result = call("/shrug well then")

      expect(result.kind).to eq(:content)
      expect(MessageFormatter.render(result.body)).to include("well then")
      expect(MessageFormatter.render(result.body)).to include("¯\\_(ツ)_/¯")
    end

    it "/me marks the message as an action with the action text as the body" do
      result = call("/me waves hello")

      expect(result.kind).to eq(:content)
      expect(result.action).to be(true)
      expect(result.body).to eq("waves hello")
    end

    it "/me with no action is a usage error, not a message" do
      result = call("/me")

      expect(result.kind).to eq(:error)
      expect(result.error).to match(/usage/i)
    end

    it "/me does not let raw HTML through to the rendered output (XSS)" do
      result = call("/me <img src=x onerror=alert(1)>")

      expect(result.kind).to eq(:content)
      rendered = MessageFormatter.render(result.body)
      expect(rendered).not_to include("<img")
      expect(rendered).not_to include("onerror")
    end
  end

  describe "action commands (change only the sender's own presence)" do
    around do |example|
      adapter = ActiveJob::Base.queue_adapter
      ActiveJob::Base.queue_adapter = :test
      example.run
      ActiveJob::Base.queue_adapter = adapter
    end

    it "/away sets the actor to away, creates no message, and fans out presence" do
      expect {
        result = call("/away")
        expect(result.kind).to eq(:handled)
        expect(result.notice).to be_present
      }.to have_enqueued_job(PresenceBroadcastJob).with(account.id)

      expect(account.reload.status).to eq("away")
    end

    it "/dnd sets the actor to do not disturb" do
      expect(call("/dnd").kind).to eq(:handled)
      expect(account.reload.status).to eq("dnd")
    end

    it "/active and its /back alias set the actor back to online" do
      account.update!(status: :away)
      expect(call("/active").kind).to eq(:handled)
      expect(account.reload.status).to eq("online")

      account.update!(status: :away)
      expect(call("/back").kind).to eq(:handled)
      expect(account.reload.status).to eq("online")
    end
  end

  describe "recognition rule" do
    it "treats an unknown /word as a command error (no message)" do
      result = call("/frobnicate now")

      expect(result.kind).to eq(:error)
      expect(result.error).to eq("Unknown command: /frobnicate")
    end

    it "passes ordinary text through unchanged" do
      expect(call("hello there").kind).to eq(:passthrough)
    end

    it "does NOT treat a path/URL as a command (slash not ending the token)" do
      expect(call("/path/to/file").kind).to eq(:passthrough)
      expect(call("see /usr/bin for details").kind).to eq(:passthrough)
    end

    it "ignores leading whitespace before a command" do
      expect(call("  /shrug").kind).to eq(:content)
    end

    it "is blank/nil-safe" do
      expect(call(nil).kind).to eq(:passthrough)
      expect(call("").kind).to eq(:passthrough)
    end
  end
end
