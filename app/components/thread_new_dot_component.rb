# THREADS-3 — the per-VIEWER "new replies" marker on a root message in the live timeline.
# Unlike ThreadIndicatorComponent (viewer-agnostic: "N replies · last reply"), this dot is
# personal — it shows only when THIS viewer has unseen replies in the thread (root author
# who hasn't peeked, or a participant whose ThreadRead marker is older than last_reply_at).
#
# Because it is per-viewer it MUST live OUTSIDE the message row (`message_<id>`): reaction /
# edit / thread-indicator broadcasts re-render that row viewer-agnostically and would wipe
# the dot. It sits as a sibling inside TimelineRowComponent with its own stable id, updated
# only by the per-account stream (BroadcastThreadReplyJob → account:#{id}:unread) and the
# thread-open clear (RoomThreadsController#show). The wrapper renders ALWAYS (empty when not
# new) so those broadcasts have a stable target even at the 0→new transition.
class ThreadNewDotComponent < ApplicationComponent
  def initialize(message:, new: false)
    @message = message
    @new = new
  end

  # Stable per-root target id — the broadcast target on the account stream. Distinct from
  # ThreadIndicatorComponent's `_thread_indicator` so the two never clobber each other.
  def wrapper_id
    "thread_newdot_#{@message.id}"
  end

  def show?
    @new
  end
end
