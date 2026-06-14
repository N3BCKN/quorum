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

    # === Per-channel allow_bots gate (server-side, EVERY path) =================
    # We block the actor TYPE (a bot account), not the access path (API). A human
    # with their own token posts normally here because they are bot=false. Routed
    # through this shared service, the guard covers both the UI composer and the
    # JSON API in one place. Adding to message.errors (not raising) keeps the
    # Boolean contract: the UI re-renders the 422 turbo stream and the API turns the
    # same RecordInvalid into its standard 422 envelope. is_a?(Room) is defensive —
    # this service only ever creates room messages.
    if message.author.bot? && message.messageable.is_a?(Room) &&
       !message.messageable.channel.allow_bots?
      message.errors.add(:base, "This channel does not allow bot accounts.")
      return false
    end
    # ===========================================================================

    return false unless message.save

    # Thread reply (THREADS-1): bump the ROOT's denormalized counters in ONE atomic
    # statement (race-safe, no read-modify-write) — drives the "N replies · last reply"
    # indicator without COUNT(*) on the timeline. Soft-delete never decrements (tombstone
    # replies still render), so the count stays truthful for this phase.
    if message.parent_message_id
      Message.where(id: message.parent_message_id)
             .update_all([ "replies_count = replies_count + 1, last_reply_at = ?", message.created_at ])
    end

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
    # Live delivery (sender included via the broadcast, so the POST response only resets
    # the composer — DM-2 lesson). A thread reply must NOT reach the main room timeline:
    # it goes to the narrow per-thread stream (open panels only) and bumps the root's
    # "N replies" indicator on the room stream — never the reply itself (THREADS-2).
    if message.parent_message_id
      BroadcastThreadReplyJob.perform_later(message.id)
    else
      BroadcastRoomMessageJob.perform_later(message.id)
    end
    # Increment unread counters at recipients (never the author) + push badges. Thread
    # replies are EXCLUDED from the main room unread (THREADS-3) — they carry their own
    # "new" signal via BroadcastThreadReplyJob, so we skip the enqueue here (and the job
    # keeps a defensive guard for any other caller).
    FanOutUnreadJob.perform_later(message.id) unless message.parent_message_id
    # Email the OFFLINE mentioned recipients; 60s grace re-checks presence at delivery.
    NotifyOfflineRecipientsJob.set(wait: 60.seconds).perform_later(message.id)
    true
  end
end
