# frozen_string_literal: true

# Shared helpers for API request specs (both the hand-written behavioural specs and
# the rswag contract specs). Lifted verbatim from the original inline definitions so
# the auth setup lives in one place. `ApiToken.issue` returns the token UNSAVED plus
# the raw secret (which only exists at issue time); we persist it and hand back the raw.
module ApiTokenHelpers
  def issue_token(account:, scopes: [ "read" ], **opts)
    token, raw = ApiToken.issue(account: account, name: "test", scopes: scopes, **opts)
    token.save!
    [ token, raw ]
  end

  def bearer(raw)
    { "Authorization" => "Bearer #{raw}" }
  end
end

RSpec.configure do |config|
  config.include ApiTokenHelpers, type: :request
end
