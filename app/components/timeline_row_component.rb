# THREADS-3 — wraps a single timeline row so the per-VIEWER thread "new replies" dot can
# live as a SIBLING of the message row, not inside it. The message row (`message_<id>`) is
# re-rendered viewer-agnostically by reaction / edit / delete / thread-indicator broadcasts;
# anything inside it is wiped on those updates. ThreadNewDotComponent (id `thread_newdot_<id>`)
# sits outside that target, so it survives and is updated only by the per-account stream.
#
# Used by MessageListComponent (initial paint) AND BroadcastRoomMessageJob (live append of a
# new root) — same wrapper both ways, so a freshly-appended root already has the dot target.
# All MessageComponent args are forwarded verbatim; only `thread_new` is added.
class TimelineRowComponent < ApplicationComponent
  def initialize(message:, thread_new: false, **message_args)
    @message = message
    @thread_new = thread_new
    @message_args = message_args
  end
end
