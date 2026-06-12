# Re-shows the channel welcome to all CURRENT members by clearing welcomed_at, off
# the request path (CLAUDE.md/scalability: an unbounded write over a hot table must
# not block the request). Scoped to status_active — a banned membership keeps its
# welcomed_at since it can't see the channel anyway. Idempotent: re-running just
# re-clears already-cleared rows.
class ResetChannelWelcomeJob < ApplicationJob
  queue_as :default

  def perform(channel_id)
    channel = Channel.find_by(id: channel_id)
    return unless channel

    channel.memberships.status_active.update_all(welcomed_at: nil)
  end
end
