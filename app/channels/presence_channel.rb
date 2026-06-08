# Tracks live presence for a Channel's members. Authorizes the subscription via
# ChannelPolicy#presence? (active members only — never inline), then streams the
# channel's presence updates. The connection itself marks this account online in
# Redis (keyed by a per-subscription id); the client pings to refresh the TTL.
# Transitions (first connection / last disconnect) fan the effective status out to
# all the account's channels.
class PresenceChannel < ApplicationCable::Channel
  # Client pings every 15s (TTL/2). Drop anything faster so a malicious tab can't
  # flood the presence Redis pool with EXPIRE/SADD churn.
  MIN_PING_INTERVAL = 10 # seconds

  def subscribed
    channel = Channel.find_by(id: params[:channel_id])
    return reject unless channel && allowed_to?(:presence?, channel)

    @conn_id = SecureRandom.uuid
    stream_from "channel:#{channel.id}:presence"
    broadcast_self if Presence.touch(current_account.id, @conn_id)
  end

  def unsubscribed
    return unless @conn_id # a rejected subscription never connected

    broadcast_self if Presence.disconnect(current_account.id, @conn_id)
  end

  # Heartbeat from the client (every TTL/2) — refreshes the Redis TTL and, if the
  # key had expired (e.g. a backgrounded tab), re-marks the account online.
  def ping
    return unless @conn_id

    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    return if @last_ping && now - @last_ping < MIN_PING_INTERVAL

    @last_ping = now
    broadcast_self if Presence.touch(current_account.id, @conn_id)
  end

  private

  def broadcast_self
    PresenceBroadcastJob.perform_later(current_account.id)
  end
end
