require "rails_helper"

RSpec.describe Account, type: :model do
  describe "#to_param" do
    it "returns the account_name handle so URLs address the account by handle, not the id" do
      account = Account.create!(account_name: "amelia.ward", email: "amelia@example.com", password: "password123")
      expect(account.to_param).to eq("amelia.ward")
      expect(account.to_param).not_to eq(account.id.to_s)
    end
  end

  describe "#bot?" do
    it "defaults to false so a normal account is never treated as an automation" do
      account = Account.create!(email: "person@example.com", password: "password123")
      expect(account.bot?).to be(false)
    end
  end

  describe "validations" do
    it "is valid with email and a password (account_name set later)" do
      account = Account.new(email: "alice@example.com", password: "password123")
      expect(account).to be_valid
    end

    it "is valid without an account_name (chosen later in onboarding)" do
      account = Account.new(email: "noname@example.com", password: "password123")
      expect(account).to be_valid
      expect(account.account_name).to be_nil
    end

    it "requires an email" do
      account = Account.new(account_name: "alice", password: "password123")
      expect(account).not_to be_valid
      expect(account.errors[:email]).to be_present
    end

    it "rejects a malformed email" do
      account = Account.new(account_name: "alice", email: "not-an-email", password: "password123")
      expect(account).not_to be_valid
      expect(account.errors[:email]).to be_present
    end

    it "enforces case-insensitive email uniqueness" do
      Account.create!(account_name: "alice", email: "alice@example.com", password: "password123")
      dup = Account.new(account_name: "alice2", email: "ALICE@example.com", password: "password123")
      expect(dup).not_to be_valid
      expect(dup.errors[:email]).to be_present
    end

    it "enforces case-insensitive account_name uniqueness" do
      Account.create!(account_name: "alice", email: "alice@example.com", password: "password123")
      dup = Account.new(account_name: "ALICE", email: "alice2@example.com", password: "password123")
      expect(dup).not_to be_valid
      expect(dup.errors[:account_name]).to be_present
    end

    # account_name is injected into message HTML by MentionsHelper, which relies on it
    # carrying no markup characters — the format rule is the security invariant behind that.
    it "accepts a handle within the allowed alphabet" do
      account = Account.new(account_name: "amelia.ward-1_x", email: "h@example.com", password: "password123")
      expect(account).to be_valid
    end

    it "rejects an account_name containing HTML/markup characters" do
      account = Account.new(account_name: %(x"><img src=x onerror=alert(1)>), email: "evil@example.com", password: "password123")
      expect(account).not_to be_valid
      expect(account.errors[:account_name]).to be_present
    end

    it "rejects whitespace and other out-of-alphabet characters" do
      expect(Account.new(account_name: "has space", email: "s@example.com")).not_to be_valid
      expect(Account.new(account_name: "naïve", email: "u@example.com")).not_to be_valid
    end
  end

  describe "OAuth-only accounts" do
    it "is valid without a password (nullable password_digest)" do
      account = Account.new(account_name: "bob", email: "bob@example.com")
      expect(account).to be_valid
    end
  end

  describe "password length" do
    it "rejects a password shorter than 8 characters" do
      account = Account.new(account_name: "carol", email: "carol@example.com", password: "short")
      expect(account).not_to be_valid
      expect(account.errors[:password]).to be_present
    end
  end

  describe "associations" do
    it "has many identities (destroyed with the account)" do
      assoc = Account.reflect_on_association(:identities)
      expect(assoc.macro).to eq(:has_many)
      expect(assoc.options[:dependent]).to eq(:destroy)
    end

    it "has many sessions (destroyed with the account)" do
      assoc = Account.reflect_on_association(:sessions)
      expect(assoc.macro).to eq(:has_many)
      expect(assoc.options[:dependent]).to eq(:destroy)
    end
  end

  describe "avatar validation" do
    let(:account) { Account.new(email: "ava@example.com", password: "password123") }

    # Attach a blob with chosen metadata without writing real bytes — the size
    # check reads the blob's byte_size. Mirrors the Message image spec helper.
    def attach_blob(record, content_type:, byte_size: 1.kilobyte, filename: "a.png")
      blob = ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new("x"), filename: filename, content_type: content_type
      )
      blob.update_columns(byte_size: byte_size)
      record.avatar.attach(blob)
    end

    it "accepts a valid image" do
      attach_blob(account, content_type: "image/png")
      expect(account).to be_valid
    end

    it "rejects a non-image attachment" do
      attach_blob(account, content_type: "application/pdf", filename: "doc.pdf")
      expect(account).not_to be_valid
      expect(account.errors[:avatar]).to be_present
    end

    it "rejects an upload whose bytes are not an image even when declared image/png" do
      svg = %(<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"></svg>)
      tempfile = Tempfile.new(%w[evil .png]).tap { |f| f.binmode; f.write(svg); f.rewind }
      upload = ActionDispatch::Http::UploadedFile.new(
        tempfile: tempfile, filename: "evil.png", type: "image/png"
      )
      account.avatar.attach(upload)

      expect(account).not_to be_valid
      expect(account.errors[:avatar]).to be_present
    ensure
      tempfile&.close!
    end

    it "rejects an avatar larger than 5 MB" do
      attach_blob(account, content_type: "image/png", byte_size: 6.megabytes)
      expect(account).not_to be_valid
      expect(account.errors[:avatar]).to be_present
    end

    it "is valid with no avatar attached" do
      expect(account).to be_valid
    end
  end

  describe "optional profile fields" do
    let(:account) { Account.new(email: "p@example.com", password: "password123") }

    it "is valid with every profile field blank (an empty profile is fine)" do
      expect(account).to be_valid
    end

    describe "custom_status" do
      it "accepts a short note" do
        account.custom_status = "🌴 On vacation"
        expect(account).to be_valid
      end

      it "rejects text over the length cap" do
        account.custom_status = "x" * (Account::CUSTOM_STATUS_MAX_LENGTH + 1)
        expect(account).not_to be_valid
        expect(account.errors[:custom_status]).to be_present
      end
    end

    describe "bio" do
      it "rejects text over the length cap" do
        account.bio = "x" * (Account::BIO_MAX_LENGTH + 1)
        expect(account).not_to be_valid
        expect(account.errors[:bio]).to be_present
      end
    end

    describe "birth_year" do
      it "is valid when blank" do
        account.birth_year = nil
        expect(account).to be_valid
      end

      it "rejects a year before the sanity floor" do
        account.birth_year = 1800
        expect(account).not_to be_valid
        expect(account.errors[:birth_year]).to be_present
      end

      it "rejects a year in the future" do
        account.birth_year = Date.current.year + 1
        expect(account).not_to be_valid
        expect(account.errors[:birth_year]).to be_present
      end
    end

    describe "timezone" do
      it "accepts a known ActiveSupport::TimeZone name" do
        account.timezone = "Warsaw"
        expect(account).to be_valid
      end

      it "rejects an unknown zone" do
        account.timezone = "Middle-earth"
        expect(account).not_to be_valid
        expect(account.errors[:timezone]).to be_present
      end
    end

    describe "professional links (URL safety)" do
      it "accepts an https website" do
        account.website_url = "https://example.com/me"
        expect(account).to be_valid
      end

      # The scheme guard is the XSS invariant — a javascript: URL must never reach
      # an href attribute.
      it "rejects a javascript: scheme" do
        account.website_url = "javascript:alert(1)"
        expect(account).not_to be_valid
        expect(account.errors[:website_url]).to be_present
      end

      it "rejects a non-http(s) scheme" do
        account.website_url = "ftp://files.example.com"
        expect(account).not_to be_valid
        expect(account.errors[:website_url]).to be_present
      end

      it "accepts a github.com link but rejects an off-host one" do
        account.github_url = "https://github.com/octocat"
        expect(account).to be_valid

        account.github_url = "https://evil.example.com/octocat"
        expect(account).not_to be_valid
        expect(account.errors[:github_url]).to be_present
      end

      it "accepts a linkedin.com link but rejects an off-host one" do
        account.linkedin_url = "https://www.linkedin.com/in/someone"
        expect(account).to be_valid

        account.linkedin_url = "https://notlinkedin.com/in/someone"
        expect(account).not_to be_valid
        expect(account.errors[:linkedin_url]).to be_present
      end
    end
  end

  describe "banner validation" do
    let(:account) { Account.new(email: "ban@example.com", password: "password123") }

    def attach_blob(record, content_type:, byte_size: 1.kilobyte, filename: "b.png")
      blob = ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new("x"), filename: filename, content_type: content_type
      )
      blob.update_columns(byte_size: byte_size)
      record.banner.attach(blob)
    end

    it "accepts a valid image" do
      attach_blob(account, content_type: "image/png")
      expect(account).to be_valid
    end

    it "rejects an upload whose bytes are not an image even when declared image/png" do
      svg = %(<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"></svg>)
      tempfile = Tempfile.new(%w[evil .png]).tap { |f| f.binmode; f.write(svg); f.rewind }
      upload = ActionDispatch::Http::UploadedFile.new(
        tempfile: tempfile, filename: "evil.png", type: "image/png"
      )
      account.banner.attach(upload)

      expect(account).not_to be_valid
      expect(account.errors[:banner]).to be_present
    ensure
      tempfile&.close!
    end

    it "rejects a banner larger than 8 MB" do
      attach_blob(account, content_type: "image/png", byte_size: 9.megabytes)
      expect(account).not_to be_valid
      expect(account.errors[:banner]).to be_present
    end

    it "is valid with no banner attached" do
      expect(account).to be_valid
    end
  end

  describe "login-method guard (#can_unlink_identity?)" do
    it "is false when an OAuth-only account has a single identity (last method)" do
      account = Account.create!(email: "solo@example.com") # no password
      account.identities.create!(provider: "google_oauth2", uid: "g-1")

      expect(account.login_method_count).to eq(1)
      expect(account.can_unlink_identity?).to be(false)
    end

    it "is true when a password also exists alongside the identity" do
      account = Account.create!(email: "pw@example.com", password: "password123")
      account.identities.create!(provider: "google_oauth2", uid: "g-2")

      expect(account.login_method_count).to eq(2)
      expect(account.can_unlink_identity?).to be(true)
    end

    it "is true with two linked identities and no password" do
      account = Account.create!(email: "two@example.com")
      account.identities.create!(provider: "google_oauth2", uid: "g-3")
      account.identities.create!(provider: "linkedin", uid: "l-3")

      expect(account.can_unlink_identity?).to be(true)
    end
  end

  describe "notification preferences" do
    it "falls back to documented defaults when unset" do
      account = Account.new(email: "n@example.com")
      expect(account.notification_pref?(:direct_messages)).to be(true)
      expect(account.notification_pref?(:channel_activity)).to be(false)
    end

    it "reads a stored boolean over the default" do
      account = Account.new(email: "n2@example.com", notification_preferences: { "channel_activity" => true })
      expect(account.notification_pref?(:channel_activity)).to be(true)
    end
  end

  describe "email confirmation" do
    include ActiveSupport::Testing::TimeHelpers

    let(:account) { Account.create!(email: "confirm@example.com", password: "password123") }

    it "is unconfirmed when email_confirmed_at is nil" do
      expect(account.email_confirmed?).to be(false)
    end

    it "confirm_email! sets the timestamp and reports confirmed" do
      expect { account.confirm_email! }.to change { account.reload.email_confirmed? }.from(false).to(true)
      expect(account.email_confirmed_at).to be_present
    end

    it "confirm_email! is idempotent (a second call does not move the timestamp)" do
      account.confirm_email!
      first = account.reload.email_confirmed_at
      expect(account.confirm_email!).to be(true)
      expect(account.reload.email_confirmed_at).to eq(first)
    end

    describe "the email_confirmation token" do
      it "round-trips back to the account" do
        token = account.generate_token_for(:email_confirmation)
        expect(Account.find_by_token_for(:email_confirmation, token)).to eq(account)
      end

      it "is single-use: stops resolving once the email is confirmed" do
        token = account.generate_token_for(:email_confirmation)
        account.confirm_email!
        expect(Account.find_by_token_for(:email_confirmation, token)).to be_nil
      end

      it "expires after 24 hours" do
        token = account.generate_token_for(:email_confirmation)
        travel 25.hours do
          expect(Account.find_by_token_for(:email_confirmation, token)).to be_nil
        end
      end
    end

    it "clears confirmation when the email changes on a confirmed account" do
      account.confirm_email!
      account.update!(email: "new-address@example.com")
      expect(account.reload.email_confirmed?).to be(false)
    end
  end
end
