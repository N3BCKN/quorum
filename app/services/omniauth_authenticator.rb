# Finds or creates an Account from an OmniAuth callback and links the OAuth
# Identity, implementing the Fork 3 (OAuth <-> email collision) policy:
#
#   - Auto-link to an existing password Account ONLY when the provider asserts a
#     verified email that matches that Account's email.
#   - Otherwise (unverified, or no explicit email_verified flag) block and tell
#     the user to log in first and link explicitly.
#   - OAuth-only accounts are allowed (nullable password_digest).
#
# Returns a Result with #status (:ok | :must_login_to_link) and #account.
class OmniauthAuthenticator
  Result = Struct.new(:status, :account, keyword_init: true) do
    def ok? = status == :ok
  end

  SUPPORTED_PROVIDERS = %w[google_oauth2 linkedin].freeze

  def initialize(auth, current_account: nil)
    @auth = auth
    @current_account = current_account
  end

  def call
    return Result.new(status: :must_login_to_link, account: nil) unless SUPPORTED_PROVIDERS.include?(provider)

    # 1. Known Identity -> just sign in its account.
    if (identity = Identity.find_by(provider: provider, uid: uid))
      return Result.new(status: :ok, account: identity.account)
    end

    # 2. Already logged in -> explicit link of a new Identity to the current account.
    if @current_account
      link_identity(@current_account)
      return Result.new(status: :ok, account: @current_account)
    end

    # 3. Logged out, new Identity -> look at the provider email.
    if email.present? && (existing = Account.find_by(email: email))
      if email_verified? && existing.email == email
        link_identity(existing) # safe auto-link: verified, matching email
        existing.confirm_email! # provider proved ownership; idempotent if already confirmed
        return Result.new(status: :ok, account: existing)
      end

      # Collision: email belongs to an account but not safely verifiable. Block.
      return Result.new(status: :must_login_to_link, account: nil)
    end

    # 4. No account with this email -> create a fresh OAuth-only account.
    Result.new(status: :ok, account: create_account_with_identity)
  end

  private

  def provider = @auth["provider"]
  def uid = @auth["uid"]

  def email
    @email ||= @auth.dig("info", "email")&.strip&.downcase
  end

  # Strict: a missing flag counts as UNVERIFIED (confirmed Fork 3 decision).
  def email_verified?
    raw = @auth.dig("extra", "raw_info", "email_verified")
    raw = @auth.dig("info", "email_verified") if raw.nil?
    raw == true || raw == "true"
  end

  def link_identity(account)
    account.identities.create!(provider: provider, uid: uid)
  end

  def create_account_with_identity
    Account.transaction do
      account = Account.create!(
        email: email,
        account_name: unique_account_name,
        # Provider already verified this email -> confirmed on creation, no re-verify.
        email_confirmed_at: (Time.current if email_verified?)
      )
      account.identities.create!(provider: provider, uid: uid)
      account
    end
  end

  # Derive a unique handle from the provider name/email, deduped with a suffix.
  def unique_account_name
    base = (@auth.dig("info", "name") || email.to_s.split("@").first || provider)
           .to_s.strip.downcase.gsub(/[^a-z0-9_]+/, "_").gsub(/\A_+|_+\z/, "")
    base = "user" if base.blank?

    candidate = base
    suffix = 0
    while Account.exists?(account_name: candidate)
      suffix += 1
      candidate = "#{base}#{suffix}"
    end
    candidate
  end
end
