class ConversationPolicy < ApplicationPolicy
  # Reading a conversation (and, via MessagePolicy#create?/#index? delegation,
  # writing in it) is participant-only. Single source of truth — never inline a
  # participation check in a controller/view/channel.
  def show?
    participant?
  end

  # Index is scope-gated (rows are restricted by relation_scope); any signed-in
  # account may view "their" list.
  def index?
    true
  end

  # The conversation list: only conversations the account participates in. Keeps
  # the per-row participation check out of the view (no N+1).
  relation_scope do |scope|
    next scope.none if account.nil?

    scope.joins(:conversation_participants)
         .where(conversation_participants: { account_id: account.id })
  end

  private

  def participant?
    account.present? && record.participant?(account)
  end
end
