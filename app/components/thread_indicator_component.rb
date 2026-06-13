# The "N replies · last reply" indicator on a ROOT message in the live room timeline
# (THREADS-1/2). Extracted from MessageComponent into its own component so a single
# broadcast (BroadcastThreadReplyJob) can refresh just this element live — including
# the 0→1 transition: the wrapper renders ALWAYS (empty until the root has replies),
# so its stable id is always present in the DOM for the broadcast to replace.
# Count/time read from the root's denormalized columns (no query).
class ThreadIndicatorComponent < ApplicationComponent
  def initialize(message:)
    @message = message
  end

  # Stable wrapper id — the broadcast target. Matches the un-prefixed timeline copy of
  # the root (broadcasts target the timeline, never the panel copy).
  def wrapper_id
    "#{dom_id(@message)}_thread_indicator"
  end

  # The button shows only once the root actually has replies; before that the wrapper
  # is an empty placeholder waiting for the first reply's broadcast.
  def show?
    @message.replies_count.to_i.positive?
  end

  # Thread panel for THIS message as a root. Derived from the room, like MessageComponent.
  def thread_path
    room = @message.messageable
    helpers.channel_room_message_thread_path(room.channel, room, @message)
  end

  def last_reply_timestamp
    @message.last_reply_at&.strftime("%l:%M %p")&.strip
  end
end
