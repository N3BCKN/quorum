# Pre-generates the :thumb variant for a channel's avatar off the request path
# (CLAUDE.md/scalability: never process variants inline). Idempotent — operates
# on an id and re-running just re-confirms the already-processed variant.
class ProcessChannelAvatarJob < ApplicationJob
  queue_as :default

  def perform(channel_id)
    channel = Channel.find_by(id: channel_id)
    return unless channel&.avatar&.attached?

    channel.avatar.variant(:thumb).processed
  end
end
