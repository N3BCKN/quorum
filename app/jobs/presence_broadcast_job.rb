# Fans an account's current effective status out to the per-channel presence
# streams (narrow `channel:<id>:presence`, never a firehose). Heavy work
# (membership query, component render) runs here, off the Action Cable callback.
#
# Two modes:
# - perform(account_id)              => fan out to every channel the account is an
#                                       ACTIVE member of (presence/status transition).
# - perform(account_id, channel_id)  => one channel, forced offline. Used when the
#                                       account just lost access to that channel
#                                       (ban): its membership is no longer active,
#                                       so the normal fan-out skips it, leaving a
#                                       stale "online" dot for the channel's members
#                                       until reload. This clears it immediately.
class PresenceBroadcastJob < ApplicationJob
  queue_as :realtime

  def perform(account_id, channel_id = nil)
    account = Account.find_by(id: account_id)
    return unless account

    if channel_id
      channel = Channel.find_by(id: channel_id)
      broadcast(channel, account, online: false) if channel
    else
      online = Presence.online?(account_id)
      account.memberships.status_active.includes(:channel).find_each do |membership|
        broadcast(membership.channel, account, online: online)
      end
    end
  end

  private

  def broadcast(channel, account, online:)
    Turbo::StreamsChannel.broadcast_replace_to(
      "channel:#{channel.id}:presence",
      target: "presence_c#{channel.id}_a#{account.id}",
      renderable: PresenceDotComponent.new(account: account, channel: channel, online: online),
      layout: false
    )
  end
end
