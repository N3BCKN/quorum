# A single presence dot for a member, scoped to one Channel. The dot's id is
# stable per (channel, account) so PresenceBroadcastJob can Turbo-replace it on a
# status change — the SAME component renders it on first load and on broadcast, so
# the markup is never duplicated in JS.
#
# Shows the EFFECTIVE status: user-set status (dnd/away/offline) overrides the
# technical `online:` signal (Presence.effective_status). `online:` is passed in
# (batched by the caller) so this component never touches Redis per row.
class PresenceDotComponent < ApplicationComponent
  COLORS = {
    "online"  => "bg-online",
    "away"    => "bg-away",
    "dnd"     => "bg-dnd",
    "offline" => "bg-text-2/40"
  }.freeze

  def initialize(account:, channel:, online:)
    @account = account
    @channel = channel
    @online = online
  end

  def dot_id
    "presence_c#{@channel.id}_a#{@account.id}"
  end

  def effective_status
    Presence.effective_status(user_status: @account.status, online: @online)
  end

  def dot_class
    COLORS.fetch(effective_status, COLORS["offline"])
  end
end
