# Ephemeral "X is typing…" signal for a Room or Conversation. Authorizes the
# stream with the SAME policy as the message channels (RoomPolicy#show? /
# ConversationPolicy#show?), then re-broadcasts a tiny JSON payload on a separate
# `…:typing` stream. Nothing is persisted — not in PostgreSQL, not in Redis.
# Expiry lives entirely on the client (a per-account timeout). Modeled on
# PresenceChannel, but lighter: no Redis touch, one stream, zero DB work per
# signal (the display name is resolved once at subscribe and memoized).
class TypingChannel < ApplicationCable::Channel
  # Client emits at most once per ~3s while typing; drop anything faster so a
  # malicious tab can't flood the stream. Mirrors PresenceChannel::MIN_PING_INTERVAL.
  MIN_TYPING_INTERVAL = 2 # seconds

  def subscribed
    if (room = Room.find_by(id: params[:room_id]))
      return reject unless allowed_to?(:show?, room)

      @stream = "room:#{room.id}:typing"
      @name = room_display_name(room)
    elsif (conversation = Conversation.find_by(id: params[:conversation_id]))
      return reject unless allowed_to?(:show?, conversation)

      @stream = "conversation:#{conversation.id}:typing"
      @name = current_account.account_name
    else
      return reject
    end

    stream_from @stream
  end

  # Throttled "still typing" pulse. The server controls account_id + name, so a
  # client cannot spoof someone else's identity.
  def typing
    return unless @stream

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    return if @last_typing && now - @last_typing < MIN_TYPING_INTERVAL

    @last_typing = now
    ActionCable.server.broadcast(@stream, { type: "typing", account_id: current_account.id, name: @name })
  end

  # Immediate clear (message sent / field emptied). Never throttled.
  def stopped
    return unless @stream

    @last_typing = nil
    ActionCable.server.broadcast(@stream, { type: "stopped", account_id: current_account.id })
  end

  private

  # Per-channel display name, same resolution as BroadcastRoomMessageJob.
  def room_display_name(room)
    room.channel.memberships.status_active
        .find_by(account_id: current_account.id)&.display_name ||
      current_account.account_name
  end
end
