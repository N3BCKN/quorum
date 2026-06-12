# The single source of truth for CREATING a room message — the pipeline that runs
# AFTER authorization, shared by the UI composer (MessagesController#create) and the
# JSON API (Api::V1::MessagesController#create). Routing both paths through here is
# what makes an API "bot" a first-class poster: an API message gets mention
# resolution, the live broadcast, unread fan-out and offline notifications for free,
# instead of an out-of-band Message.create! that would silently skip all of it.
#
# It receives an already-built, UNSAVED Message (so the caller can authorize! it
# first — Action Policy is controller-driven and the API base controller's
# verify_authorized demands an explicit authorize!) plus the policy-computed
# can_everyone flag. Sits alongside ResolveMentions / ResolveMentionScope and shares
# their module_function style.
module CreateRoomMessage
  module_function

  # message:      an unsaved Message already built on the room and authorized by the caller.
  # can_everyone: allowed_to?(:mention_everyone?, room) — computed by the caller so the
  #               rank check stays in RoomPolicy and never leaks inline here.
  # Returns true on success, false if the message is invalid (caller renders the errors).
  def call(message:, can_everyone:)
    # Persist :pending so the row broadcasts with a "processing" player until the
    # transcode finishes (mirrors lazy image variants). No-op for the API (it never
    # attaches a voice note), but keeping it here centralizes "create correctly".
    message.voice_note_status = :pending if message.voice_note.attached?

    # === EXTENSION POINT (future slice): per-channel allow_bots gate ===========
    # There is no concept of a bot account today, so nothing is blocked. When bot
    # accounts arrive, reject here when message.author is a bot and the channel
    # disallows bots. Keep it a single early `return false` so the future slice is
    # a line, not a rebuild.
    # ===========================================================================

    return false unless message.save

    # Resolve the COLLECTIVE scope (@everyone / @here) first — authorization comes
    # from RoomPolicy via the can_everyone flag (never an inline rank check); a
    # member's @everyone is silently downgraded. The scope drives the @-badge fan-out.
    ResolveMentionScope.call(message, can_everyone: can_everyone)
    # Persist individual @-mentions before fan-out/broadcast so both read the durable
    # rows: the broadcast highlights them and FanOutUnreadJob flags the mention badge.
    ResolveMentions.call(message)
    # Variants/transcode off the request path — never inline (scalability/CLAUDE.md).
    ProcessMessageImagesJob.perform_later(message.id) if message.images.attached?
    TranscodeVoiceNoteJob.perform_later(message.id)   if message.voice_note.attached?
    # Live delivery: appended for every subscriber (sender included) via the broadcast.
    BroadcastRoomMessageJob.perform_later(message.id)
    # Increment unread counters at recipients (never the author) + push badges.
    FanOutUnreadJob.perform_later(message.id)
    # Email the OFFLINE mentioned recipients; 60s grace re-checks presence at delivery.
    NotifyOfflineRecipientsJob.set(wait: 60.seconds).perform_later(message.id)
    true
  end
end
