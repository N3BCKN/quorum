# DOMAIN.md — proposed domain model

Status: **proposal for review.** The spine (Account → Membership → Channel →
Room → Message) is settled; three forks at the bottom need your call. The auth
slice (slice 1) depends only on `Account` + `Identity`, both stable here, so you
can start it before resolving the forks.

Notation: `*` = indexed, `!` = unique index. Soft delete via `deleted_at` where
noted (matches your audit-trail preference).

## Identity & people

### Account
The global identity. One per person.
- `account_name` !  — global handle (the thing that is NOT the channel name)
- `email` !
- `password_digest`  — Rails native auth (`has_secure_password`); nullable only
  if you allow OAuth-only accounts (see Fork 3)
- `status`  — enum: `online | away | dnd | offline` (user-set; technical
  presence lives in Redis, not here)
- timestamps
- has_many: memberships, identities, authored messages (`author_id`),
  conversation_participants

### Identity
OAuth links (Google, LinkedIn). Native email/password stays on Account.
- `account_id` *
- `provider`  — `google_oauth2 | linkedin`
- `uid`
- unique index on `(provider, uid)`
- belongs_to: account

## Channels, ranks, membership

### Channel
Top-level joinable space (≈ Slack workspace).
- `name`, `slug` !
- `visibility`  — enum: `public` (searchable) | `private` (invite-only)
- `owner_id` *  — Account that created it
- timestamps
- index on `visibility` (public-channel search)
- has_many: memberships, rooms, invitations, (ranks — Fork 2)

### Membership  ← carries the per-channel identity
Account ⇄ Channel join. **This is where `display_name` lives.**
- `account_id` *, `channel_id` *
- unique index `(account_id, channel_id)`
- `display_name`  — the name shown for this Account *in this Channel*
  (≠ `Account#account_name`)
- `role` / `rank_id`  — see Fork 2
- `status`  — enum: `active | banned`
- `joined_at`
- composite index `(channel_id, role)` for member lists by rank

### Room  ← messages happen here
Sub-space inside a Channel (≈ Slack channel).
- `channel_id` *, `name`, `slug`
- unique `(channel_id, slug)`
- `min_role` / `min_rank_level`  — rank gate for restricted rooms (Fork 2)
- `position`
- timestamps
- belongs_to: channel; has_many: messages (as messageable)

## Direct messages

### Conversation
DM container (1:1 or group).
- `kind`  — enum: `direct | group`
- timestamps
- has_many: conversation_participants, messages (as messageable)
- For 1:1 dedup, see Fork (DM dedup) below.

### ConversationParticipant
- `conversation_id` *, `account_id` *
- unique `(conversation_id, account_id)`
- `last_read_message_id`  — drives unread counts

## Messages & engagement

### Message  ← polymorphic (Fork 1)
- `messageable_type`, `messageable_id`  — Room **or** Conversation
- `author_id` *
- `body` (text)
- `images`  — Active Storage `has_many_attached` (works in Rooms **and** DMs)
- `edited_at`, `deleted_at`  — soft delete + edit audit
- timestamps
- **cursor-pagination index**: `(messageable_type, messageable_id, created_at, id)`
- has_many: reactions, mentions

### Reaction
- `message_id` *, `account_id` *, `emoji`
- unique `(message_id, account_id, emoji)`

### Mention
Stored (not parse-on-render) so @-calls drive notifications and querying.
- `message_id` *, `account_id` *  (the mentioned account)

## Access control & lifecycle

### Invitation
Join a private Channel via link or email.
- `channel_id` *, `inviter_id`
- `token` !  — unguessable (e.g. `SecureRandom.urlsafe_base64`)
- `email`  — nullable (null = link invite, present = email invite)
- `expires_at`, `accepted_at`, `uses` / `max_uses`
- short-lived + single-use where intended (security-reviewer enforces this)

### Ban (audit record)
If you set `Membership#status = banned`, keep a Ban row for the trail.
- `channel_id` *, `account_id` *, `banned_by_id`, `reason`, `created_at`

---

## Forks that need your decision

**Fork 1 — Message shape. (Recommended: polymorphic `messageable`.)**
One `Message` table polymorphic over Room/Conversation means reactions,
attachments, mentions, edit and soft-delete logic are written once and work
identically in rooms and DMs — which matches your "images in both" requirement.
Cost: two bounded contexts share a table; mitigate with the composite index and
scoped associations. The alternative (separate `RoomMessage` / `DirectMessage`)
gives cleaner separation but duplicates all engagement logic. I'd commit to
polymorphic unless you want hard context separation.

**Fork 2 — Ranks. (Recommended: start with a 3-value enum.)**
If ranks are fixed (`member | moderator | admin`), put a `role` enum on
Membership and gate rooms with `Room#min_role`. Simple, fast, covers your spec.
If you want Slack/Discord-style **custom named ranks per Channel with arbitrary
permissions**, introduce a `Rank` model (`channel_id`, `name`, ordered `level`,
permissions jsonb) and gate rooms with `Room#min_rank_level`. Given your
ambition this may be where you're headed — but I'd ship the enum first and
migrate to the `Rank` model only when you actually need custom ranks, because it
touches authorization everywhere.

**Fork 3 — OAuth ⇄ email collision. (Security decision.)**
When a Google/LinkedIn login returns an email that already belongs to a
password Account: (a) auto-link the Identity to that Account, (b) block and force
login-then-link, or (c) keep them separate. Auto-linking is convenient but is a
classic account-takeover vector if the provider email isn't verified. Safe
default: link only when the provider asserts a verified email AND it matches;
otherwise require the user to log in first and link explicitly. Also decide:
are OAuth-only accounts allowed (nullable `password_digest`), or is an email
account always required?

**Minor — 1:1 DM dedup.** Prevent duplicate 1:1 conversations between the same
two accounts (e.g. a canonical sorted-pair key with a unique index, or a lookup
before create). Worth deciding before the DM slice, not before auth.


## Phase 1 — Entities

### Conversation (DM container)
- `kind` — enum: direct | group
- `participants_key` ! — canonical dedup key for direct (sorted participant IDs, e.g., "3-7"); Unique index only for direct (1:1 dedup)
- timestamps
- has_many: conversation_participants, messages (as messageable)

### ConversationParticipant
- `conversation_id` *, `account_id` *
- unique (conversation_id, account_id)
- `last_read_message_id` — unread (full counters in Phase 2)
- account_id index (listing user conversations)

### Invitation (joining a private channel)
- `channel_id` *, `inviter_id` (Account)
- `token` ! — unguessable (SecureRandom.urlsafe_base64)
- `email` — nullable (null = invitation by link; given = invitation by email)
- `expires_at`, `accepted_at`, `accepted_by_id` (nullable)
- `uses`, `max_uses` — reusable link with cap; disposable email
- short-lived + disposable where necessary (enforced by security-reviewer)

### Ban (audit record)
The live flag is Membership#status = banned; a ban is a trace + reason.
For a ban: set Membership.status = banned AND create a ban.
- `channel_id` *, `account_id` *, `banned_by_id`, `reason` (nullable), created_at
- index (channel_id, account_id)

### Account — Add-ons (columns/attachments on existing model)
- `avatar` — Active Storage has_one_attached (validation only - image + size,
like Message from Slice 4)
- `notification_preferences` — jsonb, default {} (optional)
- Password change: via has_secure_password (no new schema)
- Connected OAuth accounts: via existing Identity model (no new schema)

### Presence — NO schema
The user-set status is already an enum on Account. Technical presence (live
connection) lives in Redis (heartbeat TTL from Action Cable callbacks) — no
migration. Document Redis key conventions in the realtime skill, not here.
- User-set status: already enum on Account (online/away/dnd/offline).
- Technical presence: Redis. Key presence:account:<id> with TTL; heartbeat from
Action Cable callbacks (subscribed/unsubscribed + periodic ping). Expiration TTL = offline.
- Effective status visible to others = user-set overrides technical
(dnd shows dnd even when connected; offline user-set hides presence).


### Unread / read-state (intersects rooms and DMs)
- Rooms: read-state per (account, room). Either the last_read_message_id column on Membership, or the lightweight RoomRead(membership_id, room_id,
last_read_message_id) model. Select this model if the room should have a state independent of other Membership fields.
- DM: last_read_message_id is already on ConversationParticipant.
- Unread counts calculated from (last_read_message_id, latest message
id) - NOT COUNT(*) on the hot path; cached in Redis or counted (scalability).
- Badge in nav: number of unreads per channel/conversation + mentions separately.