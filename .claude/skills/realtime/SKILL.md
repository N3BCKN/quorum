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

## Presence — Conventions (Action Cable + Redis)

Technical presence does NOT go to PostgreSQL — only to Redis. User-set status
is a separate entity (enum on Account); what others see is the EFFECTIVE status
calculated from both (rule below).

### Redis Keys
- `presence:account:<account_id>` — string/hash with TTL. Value: timestamp
of the last heartbeat (+ optionally the number of live connections if counting
multi-tab). TTL set at each heartbeat.
- `presence:channel:<channel_id>` — optional set of account_ids present in the channel,
for fast list rendering without per-member scanning. Updated on
subscribe/unsubscribe; treat as cache, per-account keys are the source of truth. - Keep presence keys on the same logical Redis database as Action Cable (NOT on Sidekiq's database) to avoid confusion with job queues.

### Heartbeat and TTL
- Per-account key TTL: 30 s.
- Heartbeat: The client pings every 15 s (half the TTL) via PresenceChannel; each ping refreshes the TTL.
- `subscribed` (PresenceChannel): Set the key + TTL, add it to the channel set,

broadcast "online".
- `unsubscribed`: Decrement/remove; if this is the last connection for this account,

broadcast "offline" (or let the TTL expire - see below).
- TTL expiration = offline. DO NOT rely solely on `unsubscribed` (hard-closing the adapter/loss of network doesn't always trigger it) - TTL is a safety feature.

### Effective Status (what others see)
User-set status takes precedence over technical status:
- user-set `dnd` → show `dnd` even when connected.
- user-set `away` → show `away` even when connected.
- user-set `offline` (invisible) → show `offline`, hide technical presence.
- user-set `online` → show technical result: Redis key alive = `online`, expired = `offline`.

### Broadcast
- Narrowest stream: `channel:<channel_id>:presence`. Never globally.
- Broadcast the effective status change (online/away/dnd/offline), not the raw connection state.
- Change user-set status (from the account menu) → update Account, calculate effective status, and broadcast to presence streams of channels the user is a member of.
- Render the presence dot using the same member list component as when first loaded—without duplicating markup in JS.

### Authorization
- `subscribed` in PresenceChannel authorizes the connection AND a specific stream:

The presence of channel members is visible only to active, unbanned members of that channel

(via policy, not inline). A non-member does not subscribe to the channel's presence stream.