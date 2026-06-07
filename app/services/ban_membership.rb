# Bans a member from a channel: flips Membership#status to banned AND writes a Ban
# audit row (who/when/why). Multi-model, multi-step => service object (CLAUDE.md).
#
# The forced disconnect of the banned account's live Action Cable sockets is NOT
# triggered here: Membership#after_update_commit(if: :access_reduced?) enqueues
# DisconnectAccountConnectionsJob on the status change. We rely on `update!` (a real
# commit) so that callback fires — never update_column.
#
# Idempotent: re-banning an already-banned member is a no-op (no duplicate audit row,
# no redundant eviction).
class BanMembership
  attr_reader :error

  def initialize(membership:, banned_by:, reason: nil)
    @membership = membership
    @banned_by = banned_by
    @reason = reason
  end

  def call
    if @membership.status_banned?
      @error = "Member is already banned."
      return false
    end

    Membership.transaction do
      @membership.update!(status: :banned)
      Ban.create!(
        channel: @membership.channel,
        account_id: @membership.account_id,
        banned_by: @banned_by,
        reason: @reason
      )
    end
    true
  rescue ActiveRecord::RecordInvalid => e
    @error = e.message
    false
  end
end
