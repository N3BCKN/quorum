# THREADS-3 — per-thread "new replies" marker (the lightweight twin of RoomRead, but
# for threads). One row per (account, thread root): `last_read_at` is when the account
# last opened that thread panel. A reply with `last_reply_at` newer than this marker is
# "new" for them. This is intentionally NOT a Redis per-thread unread counter — the
# room's main unread (Unread / RoomRead) is untouched by thread replies (THREADS-3).
class ThreadRead < ApplicationRecord
  belongs_to :account
  # The thread is keyed by its ROOT message (parent_message_id IS NULL).
  belongs_to :root_message, class_name: "Message"

  validates :last_read_at, presence: true
  validates :root_message_id, uniqueness: { scope: :account_id }
end
