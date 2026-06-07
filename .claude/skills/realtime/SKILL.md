---
name: realtime
description: This skill should be used when implementing or changing any real-time feature in the Slack-clone — Action Cable channels, Turbo Stream broadcasts, presence/online status, typing indicators, or live message delivery. It defines channel and stream naming, authorization, and broadcasting conventions.
---

# Real-time conventions (Action Cable + Turbo Streams)

Transport is Action Cable with the **Redis adapter**. We push UI via **Turbo
Stream broadcasts**, not hand-written JS subscriptions.

## Golden rule: broadcast the narrowest stream

Never broadcast to "everyone." Target the smallest correct audience:
- Room messages → stream scoped to that Room: `"room:#{room.id}"`
- Direct messages → stream scoped to that Conversation: `"conversation:#{conversation.id}"`
- Presence/status for a Channel → `"channel:#{channel.id}:presence"`

Use `[record, :messages]`-style scoping helpers where natural, but keep names
predictable and greppable.

## Authorization (mandatory)

Every channel `subscribed` must authorize the connection AND the specific stream.
A user must not be able to subscribe to a Room or Conversation they are not a
member of, or that their Rank cannot access, or from which they are banned.
Reject the subscription otherwise. Check this with an Action Policy, not inline.

## Delivering a message

1. Persist the Message (and any Active Storage attachment) in a transaction.
2. Enqueue heavy work (image variants, mention notifications) to **Sidekiq**.
3. Broadcast a Turbo Stream that **appends the rendered MessageComponent** to the
   room's message list target. Render the same component used in the initial
   page load — do not build markup twice.

## Presence vs status

- **Status** (`online | away | dnd | offline`) is user-*set* and stored on the
  Account/Membership. Broadcasting a status change is a normal Turbo Stream.
- **Technical presence** (is this Account currently connected?) is tracked in
  **Redis**, updated from Action Cable `subscribed`/`unsubscribed` callbacks,
  with a TTL heartbeat so stale connections expire. Do NOT store live-connection
  presence in PostgreSQL.

## Scale notes

- Action Cable holds a connection per client; keep the per-connection work tiny.
- Do query work in the background job that triggers the broadcast, not inside the
  channel callback.
- For fan-out to many rooms, prefer a job that broadcasts per-stream over one
  giant broadcast. See the `scalability` skill.
