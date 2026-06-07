# Pre-generates the :thumb variant for an account's avatar off the request path
# (CLAUDE.md/scalability: never process variants inline). Idempotent — operates
# on an id and re-running just re-confirms the already-processed variant.
class ProcessAccountAvatarJob < ApplicationJob
  queue_as :default

  def perform(account_id)
    account = Account.find_by(id: account_id)
    return unless account&.avatar&.attached?

    account.avatar.variant(:thumb).processed
  end
end
