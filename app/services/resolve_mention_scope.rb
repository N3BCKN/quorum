# Resolves a message's COLLECTIVE mention scope (@everyone / @here) at send time and
# persists it on the message. Deliberately separate from ResolveMentions (which writes
# one durable row per individually-mentioned account): collective mentions create NO
# per-person rows — a single `mention_scope` flag drives the @-badge for every recipient,
# resolved dynamically from the MessageRecipients boundary in FanOutUnreadJob. That keeps
# a single send cheap even in a channel with thousands of members (scalability).
#
# Authorization is NOT decided here: `can_everyone` is the Action Policy result
# (allowed_to?(:mention_everyone?, room)) computed by the caller, so rank checks stay in
# RoomPolicy and never leak inline. An unauthorized @everyone simply resolves to a lower
# scope (or none) and the literal text pings no one — the UI confirmation is not the gate.
module ResolveMentionScope
  module_function

  # @everyone / @here as standalone tokens (same boundary chars as the handle matcher,
  # so they don't fire inside an email or a longer word like "@everyones").
  EVERYONE = /(?<![a-z0-9._-])@everyone(?![a-z0-9._-])/i
  HERE     = /(?<![a-z0-9._-])@here(?![a-z0-9._-])/i

  # Returns the resolved scope symbol (:none | :room | :channel) and sets it on the
  # message. Channel (@everyone) outranks room (@here) when both are present.
  def call(message, can_everyone:)
    scope = detect(message, can_everyone:)
    unless message.mention_scope == scope.to_s
      message.update_column(:mention_scope, Message.mention_scopes[scope])
    end
    scope
  end

  def detect(message, can_everyone:)
    return :none unless message.messageable.is_a?(Room) # DMs have no collective mentions

    body = message.body.to_s
    if body.match?(EVERYONE) && can_everyone
      :channel
    elsif body.match?(HERE)
      :room
    else
      :none
    end
  end
end
