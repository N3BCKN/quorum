class ConversationPolicy < ApplicationPolicy
  # Reading a conversation (and, via MessagePolicy#create?/#index? delegation,
  # writing in it) is participant-only. Single source of truth — never inline a
  # participation check in a controller/view/channel.
  def show?
    participant?
  end

  # Posting a message INTO a conversation. Participant-only like #show?, but a
  # blocked user can't write to the blocker in an existing 1:1 (the directed-
  # contact rule). Kept SEPARATE from #show? on purpose: the blocked user can
  # still READ the thread and stay subscribed on Cable (they aren't told). Groups
  # carry no posting restriction — a block is about 1:1 directed contact.
  def post?
    return false unless participant?
    return true unless record.kind_direct?

    other = record.other_account(than: account)
    other.nil? || !other.blocking?(account)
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
