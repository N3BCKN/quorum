# Pre-generates the :display variant for an account's banner off the request path
# (CLAUDE.md/scalability: never process variants inline). Idempotent — operates
# on an id and re-running just re-confirms the already-processed variant.
class ProcessAccountBannerJob < ApplicationJob
  queue_as :default

  def perform(account_id)
    account = Account.find_by(id: account_id)
    return unless account&.banner&.attached?

    account.banner.variant(:display).processed
  end
end
