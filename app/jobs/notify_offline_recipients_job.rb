# Emails the OFFLINE recipients of a new message so an @-mention or DM is not lost
# on someone who isn't connected to see the in-app badge. The online-recipient
# already has the badge (FanOutUnreadJob), so we deliberately skip them — emailing
# them too would be double-notifying / spam.
#
# Enqueued alongside FanOutUnreadJob from the message controllers, but on the
# `:default` queue (NOT `:realtime`) and with a 60s grace delay: we re-check
# technical presence at delivery time, so a recipient who only briefly dropped (a
# reload) or who comes back and reads the badge within the minute is never emailed.
#
# Boundary: recipients come from the SAME MessageRecipients set the badge fan-out
# and mention resolution use — an email can never reach someone without access to
# the room/conversation, and the mailer only ever previews the single triggering
# message (which the recipient is authorized to read), never channel history.
#
# Anti-spam, two layers: (1) at most one email per recipient per source
# (room/conversation) per SOURCE_THROTTLE_TTL — a burst from one place collapses to
# one email; (2) a global cap of GLOBAL_MAX emails per recipient per GLOBAL_WINDOW
# across ALL sources — a backstop so someone who can manufacture many sources (many
# rooms / group DMs) still can't blast a victim's inbox. Both gates, and the offline
# gate, FAIL CLOSED (skip) on a Redis error: better to drop an email than to spam or
# to notify a connected user.
class NotifyOfflineRecipientsJob < ApplicationJob
  queue_as :default

  MAX_RECIPIENTS = 500       # mirror FanOutUnreadJob / Presence cap; truncation is logged.
  SOURCE_THROTTLE_TTL = 300  # seconds: one email per (recipient, source) per 5 min.
  GLOBAL_WINDOW = 3600       # seconds: window for the global per-recipient cap.
  GLOBAL_MAX = 10            # max emails per recipient per GLOBAL_WINDOW, all sources.

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return unless message && !message.deleted?

    case message.messageable
    when Room
      notify_mentions(message, message.messageable)
      # THREADS-3: a thread reply also signals the ROOT author (their thread got activity),
      # even without an @-mention. Mentions are handled above and take precedence (dedup
      # inside), so the root author never gets two emails for one reply.
      notify_thread_author(message) if message.parent_message_id
    when Conversation then notify_dm(message, message.messageable)
    end
  end

  private

  # Room: only the MENTIONED recipients (individual @handle, or a collective
  # @everyone/@here that covers every recipient). Never general room activity.
  def notify_mentions(message, room)
    recipients = MessageRecipients.for(message)
    eligible = message.mention_scope_none? ? message.mentions.pluck(:account_id) : recipients
    deliver(eligible, pref: :mentions, source: "room#{room.id}", mailer: :mention_email, message: message)
  end

  # Thread reply → the ROOT author only (UPROSZCZONE: not every thread participant — that
  # would be a follow/unfollow feature). Skip when the root author IS the replier (no
  # self-notify) or is already covered by notify_mentions (the @-mention email is higher
  # signal — dedup so one reply never sends two emails). Reuses the SAME offline gate,
  # per-source throttle and global cap as every other notification.
  def notify_thread_author(reply)
    root = reply.parent_message
    return unless root

    author_id = root.author_id
    # Access boundary: only email the root author if they are STILL an authorized recipient
    # of this reply — MessageRecipients enforces active (non-banned) membership, the room's
    # min_role gate, and blocker exclusion, and already drops the replier (so this also
    # covers "no self-notify"). Without this, a root author who started the thread and was
    # later banned / demoted / removed would receive the reply's preview by email (leak).
    # Same boundary the badge / mention / new-dot fan-out uses.
    recipients = MessageRecipients.for(reply)
    return unless recipients.include?(author_id)
    # Dedup: if the reply ALSO @-mentions the root author, notify_mentions already emails
    # them (higher signal) — don't send twice.
    return if mentioned_author_ids(reply, recipients).include?(author_id)

    deliver([ author_id ], pref: :thread_replies, source: "thread#{root.id}",
            mailer: :thread_reply_email, message: reply)
  end

  # The account ids notify_mentions would already email for this reply (individual @handle,
  # or every recipient under a collective @everyone/@here) — used to dedup the root author.
  # Takes the already-computed recipients so the collective case doesn't re-query.
  def mentioned_author_ids(reply, recipients)
    reply.mention_scope_none? ? reply.mentions.pluck(:account_id) : recipients
  end

  # Conversation: every other participant of the DM.
  def notify_dm(message, conversation)
    deliver(MessageRecipients.for(message), pref: :direct_messages,
            source: "conv#{conversation.id}", mailer: :direct_message_email, message: message)
  end

  def deliver(account_ids, pref:, source:, mailer:, message:)
    each_capped(account_ids) do |account_id|
      account = Account.find_by(id: account_id)
      next unless account
      next unless account.notification_pref?(pref)
      next unless Presence.offline?(account_id)         # fail-closed; re-checked after the grace delay
      next unless source_throttle_ok?(account_id, source) # consume a per-source slot
      next unless global_quota_ok?(account_id)            # then the global per-recipient cap

      NotificationMailer.with(recipient: account, message: message).public_send(mailer).deliver_later
    end
  end

  def each_capped(ids)
    capped = ids.first(MAX_RECIPIENTS)
    if ids.size > MAX_RECIPIENTS
      Rails.logger.warn("NotifyOfflineRecipientsJob: capped #{ids.size} recipients to " \
                        "#{MAX_RECIPIENTS}; the rest are not emailed for this message")
    end
    capped.each { |id| yield id }
  end

  # Per-source dedup: first write in the window returns "OK" (send); a key already
  # present returns nil (recently emailed from this source → skip). Fail CLOSED on a
  # Redis hiccup: better to drop one email than risk an unthrottled burst. Reuses the
  # unread Redis pool (logical DB /1, notification-class) under a distinct namespace.
  def source_throttle_ok?(account_id, source)
    Unread.with do |redis|
      redis.set("notif:email:a#{account_id}:#{source}", "1", nx: true, ex: SOURCE_THROTTLE_TTL)
    end
  rescue Redis::BaseConnectionError => e
    Rails.logger.warn("NotifyOfflineRecipientsJob source throttle degraded: #{e.class}: #{e.message}")
    false
  end

  # Global per-recipient cap across all sources: count emails in a rolling window and
  # suppress past GLOBAL_MAX. Only consumed once a send has cleared the offline +
  # per-source gates, so it counts would-be sends, not attempts. Distinct key
  # namespace from the per-source one (no `:source` suffix → no collision). Fail
  # CLOSED on a Redis error.
  def global_quota_ok?(account_id)
    key = "notif:email:a#{account_id}"
    count = Unread.with do |redis|
      n = redis.incr(key)
      redis.expire(key, GLOBAL_WINDOW) if n == 1 # anchor the window on the first email
      n
    end
    return true if count <= GLOBAL_MAX

    Rails.logger.warn("NotifyOfflineRecipientsJob: global cap (#{GLOBAL_MAX}/#{GLOBAL_WINDOW}s) hit " \
                      "for account #{account_id}; suppressing further emails this window")
    false
  rescue Redis::BaseConnectionError => e
    Rails.logger.warn("NotifyOfflineRecipientsJob global quota degraded: #{e.class}: #{e.message}")
    false
  end
end
