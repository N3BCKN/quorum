# Returns the single direct Conversation between two accounts, creating it (with
# both participant rows) on first contact. Multi-model op → service, not a model
# method (CLAUDE.md). Race-safe: the unique index on participants_key is the
# source of truth, so a concurrent create is rescued and the winning row reused.
class FindOrCreateDirectConversation
  attr_reader :conversation, :error

  def initialize(account:, other:)
    @account = account
    @other = other
  end

  def call
    if @other.nil? || @other.id == @account.id
      @error = "Invalid conversation participant."
      return false
    end

    # Defense-in-depth: the controller already gates on AccountPolicy#direct_message?,
    # but this service is the reusable domain op — re-assert the block here so a
    # blocked initiator can never open a DM with the blocker through any caller.
    # Neutral error (no "you are blocked" leak): the target stays unaware.
    if @other.blocking?(@account)
      @error = "Invalid conversation participant."
      return false
    end

    key = Conversation.participants_key_for(@account, @other)
    @conversation = Conversation.find_by(participants_key: key) || create!(key)
    true
  rescue ActiveRecord::RecordNotUnique
    # Lost the race — the winner committed the row; re-fetch and return it.
    @conversation = Conversation.find_by!(participants_key: key)
    true
  end

  private

  def create!(key)
    Conversation.transaction do
      conversation = Conversation.create!(kind: :direct, participants_key: key)
      conversation.conversation_participants.create!(account: @account)
      conversation.conversation_participants.create!(account: @other)
      conversation
    end
  end
end
