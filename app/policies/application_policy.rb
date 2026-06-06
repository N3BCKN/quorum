class ApplicationPolicy < ActionPolicy::Base
  # The authorization subject across the app is the signed-in Account.
  # Wired in ApplicationController via `authorize :account, through: :current_account`.
  authorize :account

  # Action Policy's Defaults module registers a required :user context. We use
  # :account instead, so relax :user to optional to avoid requiring current_user.
  authorize :user, optional: true
end
