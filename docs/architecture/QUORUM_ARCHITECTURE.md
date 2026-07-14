# Quorum — Architecture & Design Report

> A Rails 8 real-time team-chat application (a Slack-clone). This document is
> written for a senior engineer / architect who has **not** seen the code. Its
> purpose is to explain not only *how* Quorum works but *why* it is built the way
> it is — the design decisions, their trade-offs, and the alternatives that were
> rejected.
>
> Source references use repo-relative paths (e.g. `app/services/create_room_message.rb`)
> so the reader can jump straight to the code. Where a rationale cannot be inferred
> from the code alone it is flagged **[author to confirm]**.

---

## Executive summary

Quorum is a horizontally-scalable, single-codebase Rails 8 monolith implementing a
Slack-style chat product: **Accounts** join **Channels** (workspaces), whose
**Rooms** (channels, in Slack terms) hold **Messages**; there are also **Direct
Message Conversations** outside any channel. It layers reactions, @-mentions
(individual and collective), single-level threads, full-text search, per-account
unread tracking, real-time delivery, presence, notifications/email, 2FA, OAuth, a
versioned JSON API, and bot accounts.

The stack is deliberately "Rails-native + Redis" and deliberately *not* the Rails 8
Solid\* defaults: **PostgreSQL** for durable state, **Redis** in four distinct roles
(Action Cable adapter, Sidekiq queue, presence/unread counters, rate-limit store),
**Sidekiq** for background work, **Hotwire (Turbo + Stimulus)** + **ViewComponent**
for the UI, **Action Policy** for authorization, and **Rails 8 native auth** (not
Devise). The architectural through-line is *server-side enforcement of everything*:
the UI is treated as cosmetic, every access decision flows through one policy object,
and that same policy object guards the web app, the JSON API, and the real-time
channels.

The eight most important architectural decisions, each expanded later in this report:

1. **`Message#messageable` is polymorphic (`Room | Conversation`).** Room messages
   and DMs share one model, one creation pipeline, one pagination strategy, one
   attachment story, one soft-delete. (`app/models/message.rb`)
2. **A single shared message-creation pipeline** (`CreateRoomMessage`) runs *after*
   authorization and is used by both the UI composer and the JSON API — so an API
   bot is a first-class poster that gets mentions, broadcast, unread fan-out, and
   email notification for free. (`app/services/create_room_message.rb`)
3. **Unread is a Redis counter with a Postgres source of truth.** Read cursors
   (`RoomRead`, `ConversationParticipant#last_read_message_id`) are durable truth;
   Redis hashes are the hot cache that keeps the send path and badge reads off
   `COUNT(*)`. (`app/services/unread.rb`, `app/jobs/fan_out_unread_job.rb`)
4. **`@everyone`/`@here` is a single scope *flag* on the message, not N `Mention`
   rows.** Individual mentions are durable rows; collective mentions are one enum
   column resolved dynamically against the recipient boundary — avoiding fan-out that
   would kill the DB on a large channel. (`app/services/resolve_mention_scope.rb`)
5. **Authorization lives in Action Policy and is reused verbatim across web + API +
   Cable** — "a second door to the same logic." The API base controller authorizes
   `:account` sourced from a token owner instead of a session. (`app/policies/`,
   `app/controllers/api/v1/base_controller.rb`)
6. **Anti-enumeration security posture:** slugs/handles (not sequential ids) in URLs,
   private resources return a neutral 404 (never 403), the API returns indistinguishable
   401s for all auth failures, tokens are stored as digests, secrets are encrypted.
7. **Threads are single-level (root + flat replies)** and structurally separated from
   the main stream: replies live in a narrow per-thread Cable stream, are excluded
   from the room's unread counter, and carry their own "new replies" signal.
   (`app/models/message.rb`, `app/jobs/broadcast_thread_reply_job.rb`)
8. **One recipient boundary (`MessageRecipients`) is the security primitive** shared
   by unread fan-out *and* mention resolution: you can never @-mention someone the
   fan-out wouldn't reach, i.e. someone without room/DM access.
   (`app/services/message_recipients.rb`)

---

## Table of contents

1. [Macro architecture](#1-macro-architecture)
   - [1.1 Component diagram](#11-component-diagram)
   - [1.2 The stack, and why each piece](#12-the-stack-and-why-each-piece)
   - [1.3 The four roles of Redis](#13-the-four-roles-of-redis)
   - [1.4 Request lifecycle](#14-request-lifecycle)
   - [1.5 Real-time lifecycle](#15-real-time-lifecycle)
   - [1.6 Background-job lifecycle](#16-background-job-lifecycle)
2. [Data model](#2-data-model)
   - [2.1 Messaging core ERD](#21-messaging-core-erd)
   - [2.2 Accounts & auth ERD](#22-accounts--auth-erd)
   - [2.3 Channels & membership ERD](#23-channels--membership-erd)
   - [2.4 Per-entity narrative](#24-per-entity-narrative)
3. [Feature deep-dives](#3-feature-deep-dives)
   - [3.1 Messaging & the shared creation pipeline](#31-messaging--the-shared-creation-pipeline)
   - [3.2 Direct messages](#32-direct-messages)
   - [3.3 Reactions](#33-reactions)
   - [3.4 Mentions & @everyone/@here scope](#34-mentions--everyonehere-scope)
   - [3.5 Threads](#35-threads)
   - [3.6 Search](#36-search)
   - [3.7 Unread tracking](#37-unread-tracking)
   - [3.8 Notifications & email](#38-notifications--email)
   - [3.9 Pinned & saved messages](#39-pinned--saved-messages)
   - [3.10 Blocking](#310-blocking)
   - [3.11 Room post policy (restricted/locked)](#311-room-post-policy-restrictedlocked)
   - [3.12 Channel management & danger zone](#312-channel-management--danger-zone)
   - [3.13 Attachments & the file library](#313-attachments--the-file-library)
   - [3.14 2FA, OAuth, sessions](#314-2fa-oauth-sessions)
   - [3.15 The /api/v1 JSON API](#315-the-apiv1-json-api)
   - [3.16 Bot accounts & slash commands](#316-bot-accounts--slash-commands)
   - [3.17 Presence & status](#317-presence--status)
   - [3.18 Onboarding, welcome, themes](#318-onboarding-welcome-themes)
4. [Cross-cutting concerns](#4-cross-cutting-concerns)
   - [4.1 Authorization model](#41-authorization-model)
   - [4.2 Real-time architecture](#42-real-time-architecture)
   - [4.3 Performance & scalability patterns](#43-performance--scalability-patterns)
   - [4.4 Security posture](#44-security-posture)
   - [4.5 Build methodology](#45-build-methodology)
5. [Design decisions index](#5-design-decisions-index)

---

## 1. Macro architecture

Quorum is a **single deployable monolith**: one Rails codebase serves the HTML web
app, the JSON API, the Action Cable WebSocket endpoint, and (as a separate process)
the Sidekiq worker. There is no service split. The horizontal-scale story comes not
from microservices but from **stateless app servers + shared state in
Postgres/Redis** (`CLAUDE.md`: "App servers are stateless — no per-process state").
Any app server can serve any request or any socket; everything mutable lives in the
two shared stores.

### 1.1 Component diagram

```mermaid
flowchart TB
    Browser["Browser<br/>(Hotwire: Turbo + Stimulus)"]
    APIClient["API client / bot<br/>(Bearer token)"]

    subgraph App["Rails 8 monolith (stateless, N replicas)"]
        Web["Web controllers<br/>(ApplicationController)"]
        API["Api::V1 controllers<br/>(ActionController::API)"]
        Cable["Action Cable<br/>(RoomChannel, ThreadChannel,<br/>ConversationChannel, PresenceChannel, TypingChannel)"]
        Policies["Action Policy<br/>(single authz layer)"]
        Services["Service objects<br/>(app/services)"]
        Components["ViewComponents"]
    end

    Worker["Sidekiq worker process<br/>(queues: realtime > default > mailers)"]

    PG[("PostgreSQL<br/>durable truth<br/>pg_trgm + tsvector FTS")]
    subgraph RedisCluster["Redis (4 logical roles)"]
        RCable[("/1 Action Cable<br/>pub/sub")]
        RPresence[("/1 presence + unread<br/>counters")]
        RQueue[("/0 Sidekiq queue")]
        RRate[("/2 rate-limit store")]
    end
    Store["Active Storage<br/>(blobs: images, voice, docs)"]
    Mail["SMTP / mailer"]

    Browser -->|HTTP| Web
    Browser <-->|WebSocket| Cable
    APIClient -->|HTTPS + Bearer| API

    Web --> Policies
    API --> Policies
    Cable --> Policies
    Web --> Services
    API --> Services
    Web --> Components

    Services -->|enqueue| RQueue
    RQueue --> Worker
    Worker -->|broadcast Turbo Streams| RCable
    RCable -->|fan-out| Cable
    Cable --> Browser

    Web --> PG
    API --> PG
    Worker --> PG
    Services --> RPresence
    Web --> RPresence
    API --> RRate
    Web --> Store
    Worker --> Store
    Worker --> Mail
```

The three distinct execution paths to keep in mind:

- **Request path** (synchronous): HTTP → controller → policy → service → DB → render.
  Heavy work never blocks here.
- **Real-time path** (asynchronous, outbound): a Sidekiq job renders a ViewComponent
  and broadcasts a Turbo Stream over the Action Cable Redis adapter to the narrowest
  possible stream; subscribers' browsers apply the DOM patch.
- **Background path**: image variants, voice transcoding, unread fan-out, email,
  presence eviction — all enqueued from the request path and run in Sidekiq.

![App shell — left rail (channel pill strip) + room sidebar + #General message timeline](images/app-shell.png)
*App shell: the left navigation rail shows channel pills; the secondary sidebar lists rooms within the active channel; the main pane renders the paginated message timeline for #General.*

### 1.2 The stack, and why each piece

| Layer | Choice | Why this, and the trade-off |
|---|---|---|
| Framework | Rails 8 monolith | One codebase, shared models/policies across web + API + Cable. Trade-off: a single scaling unit, mitigated by statelessness. |
| Front-end | Hotwire (Turbo + Stimulus), ERB | Server-rendered HTML with SPA-feel; real-time is just server-rendered Turbo Stream fragments pushed over Cable — the **same** ViewComponent renders the initial page and the live update, so there is no duplicated client render logic. Trade-off: limited rich client-side interactivity vs. a JS SPA. |
| UI reuse | ViewComponent (`app/components/`) | Testable, encapsulated render units reused by controllers *and* broadcast jobs (e.g. `MessageComponent` renders the initial timeline row and the live-appended one identically). Partials only for trivial snippets (`CLAUDE.md`). |
| Authorization | Action Policy (`app/policies/`) | Declarative policy objects authorized against `:account`; reused identically across web, API, Cable. Chosen over inline rank checks (banned by `CLAUDE.md`) and over coupling authz to the auth library. |
| Authentication | Rails 8 native session auth + OmniAuth (Google, LinkedIn) | Lightweight, no Devise dependency; sessions are DB-backed rows (`Session`) so they are individually revocable. |
| Background jobs | Sidekiq (`config/sidekiq.yml`) | Mature, Redis-backed, strict-priority queues. Explicitly **not** Solid Queue (`CLAUDE.md` forbids the Solid\* stack). |
| Real-time | Turbo Streams broadcast over Action Cable, Redis adapter | Reuses the HTML/component render path; per-Room/per-Conversation streams keep fan-out narrow. Explicitly **not** Solid Cable. |
| Uploads | Active Storage (variants in background jobs) | Native, supports images/voice/docs as distinct attachment families on one model; variants/transcode never run inline. |
| Database | PostgreSQL | FTS via `tsvector`/GIN, trigram via `pg_trgm`, partial & composite indexes, check constraints, `jsonb`, generated columns. |
| Markdown | Redcarpet + Rouge, Loofah sanitizer | Server-side render with an allowlist sanitizer — message bodies are an XSS vector treated as hostile input. |

The recurring meta-decision: **prefer Rails-native + Redis over the Rails 8 Solid\*
defaults.** This is an explicit project constraint (`CLAUDE.md`), and it is consistent
— Redis is already required for Cable and presence, so reusing it for queue, counters
and rate limiting avoids introducing Postgres-backed queue/cache machinery.

### 1.3 The four roles of Redis

Redis is not one thing here; it is four logically separate stores, deliberately kept
on **distinct logical DBs and distinct connection pools** so one workload cannot
starve or collide with another (`config/initializers/presence.rb`, `unread.rb`,
`rate_limiting.rb`, `config/sidekiq.yml`, `config/cable.yml`):

| Role | Logical DB | Pool | Why isolated |
|---|---|---|---|
| Action Cable pub/sub | `/1` | Cable adapter | Realtime delivery backbone. |
| Presence (live-connection sets) | `/1` | dedicated `presence_redis` pool | Realtime-class keys; separate pool so heartbeats don't contend with unread. |
| Unread counters (per-account badges) | `/1` | dedicated `unread_redis` pool | Hot send-path counters; separate pool from presence by design. |
| Sidekiq queue | `/0` | Sidekiq client/server | Job durability isolated from realtime keys. |
| Rate-limit store | `/2` | `RedisCacheStore` | Counters with TTL; isolated so a limiter flush never touches cable/queue. |

A notable resilience pattern threads through all Redis use: **every Redis-backed
service degrades explicitly rather than crashing the request.** `Unread` returns
zeroed badges on a connection error and logs `degraded`; `Presence` fails *open* for
"render as offline" (safe member-list default) but fails *closed* for the
"is-confirmed-offline" email gate (it returns `false` so a notification is skipped
rather than sent to someone actually online); the rate limiter fails *open* but logs
an `ALERT` and reports to the error reporter because failing open silently disables
brute-force protection.

### 1.4 Request lifecycle

A concrete write path — **a user sends a room message via the web composer**:

```mermaid
sequenceDiagram
    actor User
    participant C as MessagesController
    participant SC as SlashCommandDispatcher
    participant P as MessagePolicy / RoomPolicy
    participant S as CreateRoomMessage
    participant DB as PostgreSQL
    participant Q as Sidekiq (Redis /0)

    User->>C: POST /channels/:c/rooms/:r/messages
    C->>SC: call(body, account)  (intercept slash commands)
    SC-->>C: passthrough | content | handled | error
    C->>C: build UNSAVED Message on the room
    C->>P: authorize! :create? (delegates to RoomPolicy#post?)
    P-->>C: allowed (post_policy + rank + archived checks)
    C->>P: allowed_to?(:mention_everyone?, room) -> can_everyone
    C->>S: call(message:, can_everyone:)
    S->>DB: message.save (+ atomic replies_count bump if reply)
    S->>DB: ResolveMentionScope + ResolveMentions (durable rows)
    S->>Q: ProcessMessageImagesJob / TranscodeVoiceNoteJob (if attached)
    S->>Q: BroadcastRoomMessageJob
    S->>Q: FanOutUnreadJob
    S->>Q: NotifyOfflineRecipientsJob (wait 60s)
    S-->>C: true
    C-->>User: Turbo Stream (reset composer only)
```

Two decisions are visible here. First, **slash commands are intercepted at the very
front of the pipeline** (`SlashCommandDispatcher`), before a `Message` is even built,
so command recognition and enforcement are server-side and identical for UI and API.
Second, **the controller's only job after authorization is to build the message and
hand it to the service**; the service owns everything that must happen "to create a
message correctly." The POST response itself only resets the composer — the message
appears in the timeline via the broadcast (so the sender's own view is updated by the
same path as everyone else's; see §4.2, the "DM-2 lesson").

### 1.5 Real-time lifecycle

Continuing the same message — **how it reaches other clients**:

```mermaid
sequenceDiagram
    participant Q as Sidekiq
    participant J as BroadcastRoomMessageJob
    participant MC as MessageComponent
    participant RC as Redis /1 (Cable adapter)
    participant Ch as RoomChannel subscribers
    actor Others as Other members' browsers

    Q->>J: perform(message_id)
    J->>J: resolve per-channel display_name, mention map (no N+1)
    J->>MC: render row (ViewComponent)
    J->>RC: broadcast_append_to "room:<id>", target: messages list
    RC->>Ch: fan-out to subscribers of room:<id>
    Ch->>Others: Turbo Stream <append> -> DOM patch
```

Key real-time decisions: streams are named on **integer record ids**
(`"room:#{room.id}"`, `"thread:#{root.id}"`, `"account:#{id}:unread"`), the
**narrowest stream possible** (never a firehose); subscription is **authorized at
subscribe time** by the same `RoomPolicy#show?` (`app/channels/room_channel.rb`); and
**all rendering happens in the background job, never in the channel callback** — the
channel only authorizes and `stream_from`. Because authorization happens only at
subscribe time, access *reductions* (ban, demotion, raised `min_role`) must actively
**evict** live sockets — see §4.2.

### 1.6 Background-job lifecycle

The job set (`app/jobs/`) maps cleanly onto latency classes, which is also the queue
priority order (`realtime > default > mailers`, strict priority — Sidekiq fully
drains `realtime` before touching `default`):

- **`realtime` queue** — `BroadcastRoomMessageJob`, `BroadcastConversationMessageJob`,
  `BroadcastThreadReplyJob`, `BroadcastReactionJob`, `BroadcastPinJob`,
  `BroadcastMessageUpdateJob`, `FanOutUnreadJob`, `PresenceBroadcastJob`,
  `MarkReadJob`, eviction jobs. These are message-adjacent and latency-sensitive.
- **`default` queue** — media processing: `ProcessMessageImagesJob`,
  `TranscodeVoiceNoteJob`, `ProcessAccountAvatarJob`, `ProcessChannelAvatarJob`,
  `ProcessAccountBannerJob`, `ResetChannelWelcomeJob`.
- **`mailers` queue** — `NotifyOfflineRecipientsJob` and Action Mailer deliveries.

The priority ordering is the trade-off resolution: a slow batch of image variants or
a backlog of emails must **never starve message-adjacent realtime work**
(`config/sidekiq.yml`). Eviction and presence are realtime because a banned user
lingering "online" or still receiving broadcasts is a correctness/security issue, not
a cosmetic delay.

---

## 2. Data model

The schema (`db/schema.rb`, version `2026_06_14_120000`) is PostgreSQL with two
extensions enabled: `plpgsql` and **`pg_trgm`** (trigram, for channel-name substring
search). It uses generated columns (`messages.body_tsv` tsvector), partial indexes,
composite keyset indexes, check constraints, `jsonb`, and array columns. Below the
schema is split into three focused ERDs so each stays legible.

### 2.1 Messaging core ERD

This is the heart of the product: the polymorphic `Message` and everything that hangs
off it.

```mermaid
erDiagram
    ROOM ||--o{ MESSAGE : "messageable (polymorphic)"
    CONVERSATION ||--o{ MESSAGE : "messageable (polymorphic)"
    ACCOUNT ||--o{ MESSAGE : authors
    MESSAGE ||--o{ MESSAGE : "parent_message (thread root)"
    MESSAGE ||--o{ REACTION : has
    MESSAGE ||--o{ MENTION : has
    MESSAGE ||--o| PINNED_MESSAGE : "pinned (shared)"
    MESSAGE ||--o{ SAVED_MESSAGE : "saved (private)"
    ACCOUNT ||--o{ REACTION : places
    ACCOUNT ||--o{ MENTION : "mentioned in"
    CONVERSATION ||--o{ CONVERSATION_PARTICIPANT : has
    ACCOUNT ||--o{ CONVERSATION_PARTICIPANT : "joins via"
    MESSAGE ||--o{ THREAD_READ : "root of"

    MESSAGE {
        bigint id PK
        string messageable_type "Room | Conversation"
        bigint messageable_id
        bigint author_id FK
        text body "raw markdown source"
        tsvector body_tsv "generated, GIN-indexed (kept only)"
        bigint parent_message_id FK "NULL = root"
        int replies_count "denormalized counter"
        datetime last_reply_at "denormalized"
        int mention_scope "none|room(@here)|channel(@everyone)"
        boolean action "/me message"
        int voice_note_status "pending|ready|failed"
        datetime deleted_at "soft delete (tombstone)"
        datetime edited_at
    }
    REACTION {
        bigint message_id FK
        bigint account_id FK
        string emoji "allowlisted set"
    }
    MENTION {
        bigint message_id FK
        bigint account_id FK
    }
    PINNED_MESSAGE {
        bigint message_id FK "unique"
        bigint pinned_by_id FK
    }
    SAVED_MESSAGE {
        bigint account_id FK
        bigint message_id FK
    }
    CONVERSATION {
        bigint id PK
        int kind "direct | group"
        string participants_key "canonical 1:1 dedup key, unique"
    }
    CONVERSATION_PARTICIPANT {
        bigint conversation_id FK
        bigint account_id FK
        bigint last_read_message_id "DM read cursor"
    }
    THREAD_READ {
        bigint account_id FK
        bigint root_message_id FK
        datetime last_read_at
    }
```

The single most consequential modelling decision is the **polymorphic
`messageable`**. Room messages and DM messages are *the same row shape*, so reactions,
mentions, pins, saves, soft-delete, attachments, keyset pagination, threads (rooms
only for now) and search all operate on one model with no branching. The alternative
— separate `RoomMessage` and `DirectMessage` tables — would have doubled every one of
those concerns. The cost of polymorphism is the lack of a DB-level FK on
`(messageable_type, messageable_id)`; this is mitigated by composite indexes
(`index_messages_on_messageable_and_cursor`) and by the access-boundary logic always
branching on `messageable_type` in exactly one place per concern.

Note the **two cursor indexes on the same columns**: one general
(`..._messageable_and_cursor`) and one *partial* on `WHERE parent_message_id IS NULL`
(`..._root_messageable_cursor`). The main timeline only ever queries root messages, so
the partial index keeps thread replies out of the main-stream scan entirely — a direct
structural expression of "threads are separated from the main stream."

### 2.2 Accounts & auth ERD

```mermaid
erDiagram
    ACCOUNT ||--o{ SESSION : "has (revocable)"
    ACCOUNT ||--o{ IDENTITY : "OAuth links"
    ACCOUNT ||--o{ API_TOKEN : "personal tokens"
    ACCOUNT ||--o{ RECOVERY_CODE : "2FA backup"
    ACCOUNT ||--o{ BLOCK : "blocks made/against"

    ACCOUNT {
        bigint id PK
        string account_name "GLOBAL handle, unique, nullable"
        string email "unique"
        datetime email_confirmed_at
        string password_digest "bcrypt; nullable (OAuth-only)"
        boolean bot "first-class bot accounts"
        int status "online|away|dnd|offline (user-set)"
        string totp_secret "ENCRYPTED at rest"
        datetime totp_enabled_at "NULL = 2FA inactive"
        bigint last_totp_step "TOTP replay guard"
        jsonb notification_preferences
    }
    SESSION {
        bigint account_id FK
        string ip_address
        string user_agent
    }
    IDENTITY {
        bigint account_id FK
        string provider
        string uid "unique per provider"
    }
    API_TOKEN {
        bigint account_id FK
        string token_digest "SHA-256, unique; raw never stored"
        string token_prefix "public lookup id, plaintext"
        string[] scopes "[read] | [read, write]"
        datetime revoked_at "soft revoke"
        datetime expires_at
        datetime last_used_at "lazy ~1/min"
    }
    RECOVERY_CODE {
        bigint account_id FK
        string code_digest "bcrypt; raw shown once"
        datetime used_at "one-time"
    }
    BLOCK {
        bigint blocker_account_id FK
        bigint blocked_account_id FK
    }
```

### 2.3 Channels & membership ERD

```mermaid
erDiagram
    ACCOUNT ||--o{ CHANNEL : owns
    CHANNEL ||--o{ MEMBERSHIP : has
    ACCOUNT ||--o{ MEMBERSHIP : joins
    CHANNEL ||--o{ ROOM : contains
    CHANNEL ||--o{ INVITATION : issues
    CHANNEL ||--o{ BAN : "ban audit"
    ROOM ||--o{ ROOM_READ : "read cursor"
    MEMBERSHIP ||--o{ ROOM_READ : "per-room cursor"

    CHANNEL {
        bigint id PK
        string name
        string slug "unique, stable, cosmetic"
        int visibility "public | private"
        bigint owner_id FK
        int memberships_count "counter cache"
        datetime archived_at "soft, reversible read-only"
        boolean allow_bots
        text welcome_message
    }
    MEMBERSHIP {
        bigint account_id FK
        bigint channel_id FK
        string display_name "PER-CHANNEL identity"
        int role "member | moderator | admin"
        int status "active | banned"
        datetime favorited_at "per-user star"
        datetime welcomed_at "welcome dismissed"
    }
    ROOM {
        bigint channel_id FK
        string name
        string slug "unique per channel, stable"
        int position "ordering"
        int min_role "NULL=open | member | moderator | admin (access gate)"
        int post_policy "everyone | restricted | locked (post gate)"
    }
    ROOM_READ {
        bigint membership_id FK
        bigint room_id FK
        bigint last_read_message_id "durable unread truth"
    }
    INVITATION {
        bigint channel_id FK
        string token_digest "unique; raw never stored (email mode)"
        string shareable_token "ENCRYPTED (link mode, recoverable)"
        string email "NULL = link invite"
        int max_uses
        int uses_count
        datetime expires_at
    }
    BAN {
        bigint channel_id FK
        bigint account_id FK
        bigint banned_by_id FK
        text reason
    }
```

### 2.4 Per-entity narrative

**Account** (`app/models/account.rb`) — the global identity. The critical naming rule
(`CLAUDE.md`): `account_name` is the *global* handle (unique, nullable, chosen in
onboarding, alphabet restricted to `[a-z0-9._-]`), distinct from
`Membership#display_name` (per-channel). The handle restriction is a **security
invariant, not cosmetics** — `MessageFormatter` injects the handle into HTML relying
on it containing no markup characters. `password_digest` is nullable because OAuth-only
accounts legitimately have no password (`has_secure_password validations: false`).
`status` is the *user-set* presence enum (distinct from technical presence in Redis).
`notification_preferences` is `jsonb` with `store_accessor` — schemaless toggles where
only keys with a real delivery path (`direct_messages`, `mentions`, `thread_replies`)
are exposed, so a key without a backend can never be saved as a working preference.
Email confirmation uses Rails 8 `generates_token_for` with `email_confirmed_at` mixed
into the signature — **no DB token column**, and the token self-invalidates on email
change and on confirmation (single-use). `bot` is a first-class boolean (see §3.16).

**Channel** (`app/models/channel.rb`) — a top-level space (Slack *workspace*).
`visibility` enum (`public`/`private`, prefixed to avoid the Ruby keywords). `slug` is
generated once on create and **never regenerated** (a rename never breaks links) — and
is explicitly **cosmetic, not a security mechanism**: access is gated by `ChannelPolicy`,
the slug is just a readable, non-enumerable URL key. Archiving is **soft and
reversible** (`archived_at`) — an archived channel is fully read-only and excluded from
active lists but retained and restorable; hard deletion is disabled (`destroy? = false`,
fail-closed). `memberships_count` is a **counter cache** so member counts never run
`COUNT(*)`. Two notable partial indexes: a "popular" index on `memberships_count DESC`
and a trigram GIN index on `name`, both scoped `WHERE visibility = 0 AND archived_at IS
NULL` — public-channel discovery never scans private/archived rows.

**Membership** (`app/models/membership.rb`) — the join between Account and Channel, and
the carrier of `display_name` and `role` (member/moderator/admin) and `status`
(active/banned). It is where authorization-relevant state lives. Two important
lifecycle callbacks express the real-time security model: when access is *reduced*
(ban or demotion) or *removed* (leaving), it enqueues `DisconnectAccountConnectionsJob`
to **evict live Cable connections** so the account must re-subscribe and re-authorize;
a just-banned member also clears only *this* channel's presence dot. `counter_cache:
true` maintains `Channel#memberships_count`.

**Room** (`app/models/room.rb`) — a sub-space inside a channel (Slack *channel*). Two
**orthogonal** enums encode two different gates: `min_role` (access — who may *enter*,
`NULL` = open to all members) and `post_policy` (who may *post* — `everyone` /
`restricted` = leadership / `locked` = nobody). Keeping them separate means an
"announcement room" (everyone reads, only leaders post) and a "leadership-only room"
(only admins enter) are independent configurations. Raising `min_role` triggers
`EvictRoomBelowMinRoleJob` (same subscribe-time-only authorization concern as
Membership). `position` orders rooms; `slug` is stable per channel.

**Conversation** + **ConversationParticipant** (`app/models/conversation.rb`,
`conversation_participant.rb`) — DM containers outside any channel. `kind` is
`direct`/`group`. The 1:1 dedup is elegant: a `participants_key` (sorted account ids
joined by `-`) with a **unique index as the race-safe source of truth** — the model
*validates presence* but deliberately **does not validate uniqueness**, because a
validation would turn a genuine race into `RecordInvalid` whereas
`FindOrCreateDirectConversation` relies on the index raising `RecordNotUnique` to
re-fetch the winner. `ConversationParticipant#last_read_message_id` is the DM twin of
`RoomRead#last_read_message_id`.

**Message** (`app/models/message.rb`) — covered above (§2.1). Additional embedded
decisions: **soft delete** (`deleted_at` + a `kept` scope) keeps a tombstone/audit
trail rather than purging; `body` is stored **raw markdown** and formatted at render
time (formatting is a render concern, cached upstream); three attachment families
(`images` with a `:display` variant, `voice_note`, `documents` — separate because docs
are never resized and served download-only); and an unusually thorough **upload
validation discipline**: every attachment type is validated against its **actual bytes
(magic numbers)**, never the spoofable client `content_type`/filename, with a positive
allowlist that rejects HTML/SVG/JS payloads. The thread columns (`parent_message_id`,
`replies_count`, `last_reply_at`) and the single-level enforcement validations are
detailed in §3.5.

**Reaction** (`app/models/reaction.rb`) — emoji on a message. A **curated allowlist**
(`EMOJI`) is the single source of truth for the model validation, the picker, and
specs. Two caps: a unique index on `(message_id, account_id, emoji)` (one of each
emoji per person) plus `MAX_PER_MESSAGE_PER_ACCOUNT = 12` (caps spread so one account
can't inflate a message's reactor set). Polymorphism-free because it hangs off Message.

**Mention** (`app/models/mention.rb`) — a durable `@account` row created at *send time*
(not parse-on-render), so it can drive the unread mention badge and later querying.
Critically, `ResolveMentions` only creates rows for **authorized recipients**, so the
mere existence of a Mention can't leak access. Unique index `(message_id, account_id)`
makes `insert_all` retries idempotent. (Collective `@everyone`/`@here` deliberately
creates *no* rows — see §3.4.)

**PinnedMessage** vs **SavedMessage** — a deliberate shared-vs-private split.
`PinnedMessage` is **shared, moderated** content (one per message, unique index,
visible to everyone with room access, `pinned_by` for attribution). `SavedMessage` is a
**private per-account bookmark** (never broadcast). Both re-filter through
`Message.searchable_by` at render so losing access later hides the message — saving
grants no lasting access.

**RoomRead** / **ConversationParticipant#last_read_message_id** / **ThreadRead** — the
three durable read cursors. `RoomRead` is per-`(membership, room)` because one
membership grants access to many rooms (so the cursor can't live on Membership).
`ThreadRead` is per-`(account, root_message)` and is deliberately a *DB marker
comparing `last_read_at` to the root's `last_reply_at`*, **not** a Redis per-thread
unread counter — because thread replies must not touch the room's main unread (§3.5,
§3.7).

**Block** (`app/models/block.rb`) — a one-directional, silent block scoped to
**directed contact** (DM initiation/posting + @-ping notification/badge/email), never
making the blocked account invisible in a room. Distinct from a channel `Ban`.

**Invitation** (`app/models/invitation.rb`) — grants access to a private channel as a
plain `:member`. The **absence of a role column is a structural escalation guard** — an
invitation can *never* grant moderator/admin. Two modes: link (multi-use, raw token
kept *encrypted* so the panel can re-display it) and email (single-use, raw token
delivered and **never stored** — digest only). DB check constraints enforce the
invariants (`email IS NULL OR max_uses = 1`, `uses_count <= max_uses`, `max_uses >= 1`).

**Ban** (`app/models/ban.rb`) — an append-only **audit** trace (who/when/why); the
*live* flag is `Membership#status = banned`. Unbanning leaves Ban rows intact.

**Session** / **Identity** / **ApiToken** / **RecoveryCode** — auth-adjacent. Sessions
are DB rows (individually revocable, list-able as "devices"). Identities are OAuth
links (`provider`+`uid` unique). `ApiToken` and `RecoveryCode` use digest-only storage
(see §3.14, §3.15). `Current` (`ActiveSupport::CurrentAttributes`) carries the
request's session/account.

---

## 3. Feature deep-dives

### 3.1 Messaging & the shared creation pipeline

Posting a message is the spine of the product, and Quorum routes **every** post —
web composer, DM composer, JSON API — through one service: `CreateRoomMessage.call`
(`app/services/create_room_message.rb`). The controller's job ends at *building the
unsaved message and authorizing it*; the service owns everything that must happen for
a message to be "created correctly":

1. Mark `voice_note_status = :pending` if a voice note is attached.
2. Enforce the **per-channel `allow_bots` gate** server-side (a bot author in a
   bot-disallowing channel is rejected here, on *every* path).
3. Save the message (and, for a thread reply, **atomically** bump the root's
   `replies_count`/`last_reply_at` via `update_all` — no read-modify-write race, no
   `COUNT(*)`).
4. Resolve collective scope (`ResolveMentionScope`) and individual mentions
   (`ResolveMentions`) into durable state.
5. Enqueue media processing (`ProcessMessageImagesJob`, `TranscodeVoiceNoteJob`).
6. Enqueue the broadcast (`BroadcastThreadReplyJob` for a reply, else
   `BroadcastRoomMessageJob`).
7. Enqueue unread fan-out (`FanOutUnreadJob`) — **skipped for thread replies**.
8. Enqueue offline-recipient email (`NotifyOfflineRecipientsJob`, 60s grace).

The rationale is stated plainly in the code: routing both paths through here "is what
makes an API bot a first-class poster" — an out-of-band `Message.create!` would
silently skip mentions, broadcast, unread, and notifications. The alternative
(duplicating this orchestration in each controller) would inevitably drift. The
service takes an **already-built, unsaved** message plus a pre-computed `can_everyone`
boolean, deliberately so the *caller* runs `authorize!` first (Action Policy is
controller-driven) and so the rank check for `@everyone` stays in `RoomPolicy`, never
leaking inline into the service. The return contract is a simple Boolean, which both
the UI (re-render 422 Turbo Stream) and the API (turn into the standard 422 envelope)
can consume.

### 3.2 Direct messages

DMs are `Conversation` + `Message` (polymorphic `messageable`). Because a DM message
is the same row as a room message, reactions, mentions, pins, saves, soft-delete,
attachments, and keyset pagination all work with no DM-specific code. What *is*
DM-specific:

- **1:1 dedup** via `participants_key` and `FindOrCreateDirectConversation`
  (`app/services/find_or_create_direct_conversation.rb`). The unique index is the
  race-safe source of truth — a lost create race is rescued (`RecordNotUnique`) and
  the winning row re-fetched. The service also re-asserts the **block gate** as
  defense-in-depth (a blocked initiator can never open a DM with the blocker through
  any caller), returning a *neutral* error so the target stays unaware.
- A separate `ConversationMessagesController` (the room `MessagesController` is
  channel/room-coupled and must not be reused — noted in `config/routes.rb`).
- A separate `ConversationChannel` and `BroadcastConversationMessageJob`.
- `ConversationPolicy` is participant-only; `post?` additionally applies the block
  rule for an existing 1:1 but is kept *separate* from `show?` so a blocked user can
  still read the thread and stays subscribed on Cable (they are never told).

### 3.3 Reactions

A reaction is a `Reaction` row (`app/models/reaction.rb`) on a polymorphic Message, so
it works identically in rooms and DMs. The emoji set is a **curated allowlist** —
single source of truth for the model validation, the picker, and specs. The endpoint
(`POST /messages/:id/reactions`, `ReactionsController`) is a **toggle** in the UI
(add-or-remove the caller's reaction), whereas the API uses **explicit verbs**
(`POST` to add, `DELETE /:emoji` to remove) — a deliberate API-design choice
(`config/routes.rb`) because explicit verbs are idempotent and clearer for
integrators than a stateful toggle. Authorization is `MessagePolicy#react?` (posting
access in a room except a *locked* room is read-only; participant-and-not-blocked in a
DM). Two abuse caps: unique `(message_id, account_id, emoji)` and a per-account
spread cap of 12. Counts are aggregated **in memory** from preloaded reactions, never
`COUNT(*)` per message.

### 3.4 Mentions & @everyone/@here scope

This is one of the cleanest scalability decisions in the codebase. There are two
kinds of mention with **two different storage strategies**:

- **Individual `@handle`** → a durable `Mention` row per resolved account, written at
  send time by `ResolveMentions` (`app/services/resolve_mentions.rb`). A handle is the
  *global* `account_name`, resolved **only within `MessageRecipients`** — so an @ can
  never reach or reveal an account outside the room/DM. Idempotent via the unique
  index.
- **Collective `@everyone`/`@here`** → a single `mention_scope` enum *flag* on the
  message (`none`/`room`/`channel`), set by `ResolveMentionScope`. There is **no
  per-person row**. `FanOutUnreadJob` flags *every* recipient as mentioned when the
  scope isn't `none`, resolving the audience dynamically from `MessageRecipients`.

The trade-off is explicit: writing N `Mention` rows for an `@everyone` in a
thousand-member channel would be a fan-out that "would kill the DB on a large
channel." The flag keeps a single send cheap regardless of channel size. The cost is
that collective mentions have no durable per-recipient record (they are reconstructed
from the boundary), which is acceptable because the badge is the only consumer.

Authorization is layered correctly: `@everyone` requires `RoomPolicy#mention_everyone?`
(channel leadership), computed by the caller and passed in as `can_everyone`; an
unauthorized `@everyone` silently downgrades and pings no one — the UI confirmation is
*not* the gate. `@here` only needs `show?`.

```mermaid
flowchart LR
    Body["message body"] --> RMS["ResolveMentionScope<br/>(@everyone gated by can_everyone)"]
    Body --> RM["ResolveMentions<br/>(@handle ∩ MessageRecipients)"]
    RMS -->|sets enum| Flag["message.mention_scope"]
    RM -->|insert_all| Rows["Mention rows (durable)"]
    Flag --> FO["FanOutUnreadJob"]
    Rows --> FO
    FO -->|collective: flag ALL recipients| Badge
    FO -->|individual: flag listed ids| Badge["@-badge per recipient"]
```

### 3.5 Threads

![Thread panel open alongside the room message stream](images/thread-panel.png)
*Thread panel: clicking "Reply in thread" on a root message slides the panel open to the right of the main stream, showing the root plus a flat list of replies. The main stream remains visible and scrollable.*

Threads are deliberately **single-level**: a root message plus a flat list of replies,
never a nested tree. A reply is an ordinary `Message` whose `parent_message_id` points
at its root (`NULL` = root). Three model validations enforce the invariant
server-side, independent of any UI affordance (`app/models/message.rb`):

- `thread_reply_is_single_level` — you may reply to a root, never to a reply (the
  parent's `parent_message_id` must be `NULL`). This is the guard that prevents any
  path (API included) from building a tree.
- `thread_reply_in_same_messageable` — a reply lives in the same Room as its root.
- `thread_reply_parent_not_deleted` — you cannot reply to a tombstone (soft-deleting a
  root freezes the thread to new replies while keeping existing replies readable).

The structural separation from the main stream is thorough:

- **Counters are denormalized** on the root (`replies_count`, `last_reply_at`), bumped
  atomically in `CreateRoomMessage` — the timeline shows "N replies · last reply"
  without `COUNT(*)`.
- **A partial index** (`...root_messageable_cursor WHERE parent_message_id IS NULL`)
  keeps replies out of main-stream scans.
- **Replies are excluded from the room's unread counter** (§3.7) — both the hot path
  (`FanOutUnreadJob` returns early on a reply) and the cold path
  (`NavUnread#backfill` filters `parent_message_id IS NULL`); the code explicitly
  notes "the two MUST agree."
- **Replies broadcast to a narrow per-thread stream** `"thread:#{root.id}"` that only
  an open thread panel subscribes to (`ThreadChannel`, authorized by the same
  `RoomPolicy#show?`). `BroadcastThreadReplyJob` does four broadcasts: append the reply
  to the open panel, refresh the panel's count divider, refresh the lightweight "N
  replies" indicator on the root *in the room stream* (the indicator only — never the
  reply markup, so nothing leaks to the room), and fan out a per-viewer **new-replies
  dot** to thread participants' own `account:#{id}:unread` streams.

The "new" signal uses `ThreadRead` (a DB marker comparing `last_read_at` to the root's
`last_reply_at`), explicitly *not* a Redis per-thread counter — keeping the room's main
unread untouched. The thread panel itself is loaded by `ThreadPanel`
(`app/services/thread_panel.rb`), a direct mirror of `RoomMessagePage`: keyset on
`(created_at, id)`, a deep-link `around_id` window, and all author/reactor names,
mention maps, pins and saves resolved across root+replies in one query each (no N+1).

```mermaid
sequenceDiagram
    actor Replier
    participant S as CreateRoomMessage
    participant DB as PostgreSQL
    participant J as BroadcastThreadReplyJob
    participant TS as "thread:<root>" (panel subscribers)
    participant RS as "room:<id>" (room subscribers)
    participant US as "account:<id>:unread" (participants)

    Replier->>S: reply (parent_message_id set)
    S->>DB: save reply + atomic replies_count++ on root
    S->>J: enqueue (NOT FanOutUnreadJob)
    J->>TS: append reply bubble + refresh count divider
    J->>RS: replace root's "N replies" indicator (no reply markup)
    J->>US: per-viewer "new replies" dot (∩ MessageRecipients)
```

### 3.6 Search

Full-text search (`app/services/message_search.rb`) is Postgres FTS over the generated
`messages.body_tsv` tsvector column, matched with `websearch_to_tsquery` and backed by
a **partial GIN index** (`WHERE deleted_at IS NULL`). It is keyset-paginated by recency
(`(created_at, id) DESC`), mirroring the timeline — never `OFFSET`, never the full set.

The access boundary is the security primitive `Message.searchable_by(account)` — a
single SQL expression (subqueries, not a Ruby id list) that reproduces
`RoomPolicy#show?`/`MessageRecipients` in one round-trip: room messages require an
active membership whose rank clears `min_role`; DM messages require participation.
Search "never surfaces a message — or its existence — outside that boundary." An
optional `scope:` (this-room / this-conversation) is applied *on top*, so it can only
shrink the result set.

Two subtle security details worth highlighting:

- **Highlighting is XSS-safe.** `ts_headline` does *not* HTML-escape the body, so its
  output is wrapped in rare control-char sentinels (U+0001/U+0002), and the body has
  any such literal bytes stripped *before* `ts_headline` runs (so a user can't forge a
  `<mark>` in their own snippet). `SearchResultComponent` HTML-escapes the snippet
  first, *then* swaps the sentinels for `<mark>`.
- **Author names** use the per-channel `display_name` for room hits and the global
  `account_name` for DM hits, resolved in batched queries (no N+1 across the result
  set).

Separately, **channel discovery** (the public catalogue) uses the **trigram GIN index**
on `channels.name` (substring match), scoped to public, non-archived channels.

### 3.7 Unread tracking

Unread is the canonical "derived value, read-hot → cache" decision. The **durable
source of truth** is the DB read cursor (`RoomRead#last_read_message_id`,
`ConversationParticipant#last_read_message_id`). The **hot cache** is a Redis hash per
`(account, scope)` with fields `count`, `mentions`, and `seen` (the highest message id
already counted) — `app/services/unread.rb`. The rationale: the send path and badge
reads must never run `COUNT(*)`.

Key design points:

- **`seen` makes the bump idempotent** (a Lua script: `id <= seen` is a no-op), so a
  Sidekiq job retry can't double-count.
- **Mentions are tracked separately** from general unread (so the nav can show an
  @-indicator distinct from count) and are **Redis-only** (no DB source) — an accepted
  trade-off: on Redis eviction the count rebuilds from the cursor but the mention
  badge resets to 0.
- **Keys carry no TTL**: they are reset on read, not expired. On memory-pressure
  eviction a cold key is rebuilt from the DB cursor on the next render
  (`NavUnread#read_or_backfill`) — a self-healing system.
- **Reads are batched** (one pipelined round-trip), and aggregates (channel total, DM
  total) are *summed* from the per-scope counters — single source, no drift.

The write path is `FanOutUnreadJob`: for each recipient (capped at 500, truncation
logged), bump the per-scope counter and broadcast the updated badge to that
recipient's own signed stream `account:#{id}:unread`. The badge payload carries only a
count and a DOM id the recipient already has — **never body or author** (no leak).
Recipients are the `MessageRecipients` boundary, so a member who can't enter a
restricted room is never incremented — the badge can't leak the room's
existence/activity.

The read path on entering a room is `MarkReadJob`: advance the durable cursor (only
ever *forward*, so concurrent reads can't un-read), zero the Redis counters, and push
the cleared badge + recomputed aggregates to the account's own stream (so other open
tabs update too). It **re-enforces the full room gate** rather than trusting its
caller (no access → no cursor write, no broadcast).

```mermaid
sequenceDiagram
    participant S as CreateRoomMessage
    participant FO as FanOutUnreadJob
    participant MR as MessageRecipients
    participant R as Redis (Unread hash)
    participant US as recipient's "account:<id>:unread"

    S->>FO: perform(message_id)  (not for thread replies)
    FO->>MR: for(message) -> authorized recipient ids (capped 500)
    loop each recipient (never the author)
        FO->>R: Unread.bump (Lua, idempotent on `seen`)
        R-->>FO: { count, mentions }
        FO->>US: broadcast badge (count + dom id only)
    end
```

### 3.8 Notifications & email

`NotifyOfflineRecipientsJob` (`:mailers`-adjacent `:default` queue, 60s grace delay)
emails recipients who are **offline** so a mention/DM isn't lost on someone not
watching the in-app badge. The online recipient already has the badge, so emailing
them too would be double-notifying. The grace delay + a **delivery-time presence
re-check** means a recipient who only briefly dropped (a reload) or who reads the
badge within the minute is never emailed.

The recipient set is again `MessageRecipients`, and the mailer only ever previews the
*single triggering message* (which the recipient is authorized to read), never channel
history. Three notification kinds map to the three exposed preference keys: room
**mentions** (individual or collective), **thread-reply** to the root author (only the
root author, deduped against the mention email so one reply never sends two), and
**DMs**. Anti-spam is two-layered: a per-`(recipient, source)` throttle (a burst from
one place collapses to one email) and a global per-recipient cap across all sources
(a backstop against a manufactured-sources attack). Every gate — offline check,
per-source throttle, global cap — **fails closed** (skip) on a Redis error: better to
drop an email than spam or notify a connected user. There are also
`EmailConfirmationMailer`, `InvitationMailer`, and `SecurityNotificationMailer`.

### 3.9 Pinned & saved messages

A deliberate shared-vs-private split (both polymorphic, working in rooms and DMs):

- **Pinned** (`PinnedMessage`) — shared, moderated, broadcast. One per message
  (`POST/DELETE /messages/:id/pin`). `MessagePolicy#pin?`: in a room only channel
  leadership may pin/unpin (same gate as deleting anyone's message) — *even on their
  own message*; in a DM any participant except a blocked user. The pinned panel
  (`PinnedMessagesPanel`) is a Turbo Frame gated by the messageable's `show?`.
- **Saved** (`SavedMessage`) — private per-account bookmark, **no broadcast**
  (`POST/DELETE /messages/:id/save`, `MessagePolicy#save?` = read access). The global
  "Saved" view (`SavedMessagesList`) spans channels + DMs and **re-filters through
  `Message.searchable_by`** so a message in a channel you later left/were banned from
  never resurfaces — saving grants no lasting access.

### 3.10 Blocking

A `Block` is one-directional, silent, and scoped to **directed contact** only: DM
initiation/posting and @-ping notification/badge/email. It deliberately does *not*
make the blocked account invisible in a room (their messages still render). The
enforcement lives in two reused places: `MessageRecipients#exclude_blockers` (one
indexed query that drops anyone who blocked the author from fan-out/mentions/email)
and `ConversationPolicy#post?` / `FindOrCreateDirectConversation` (DM gate). The
blocked side is never told, and errors are neutral.

### 3.11 Room post policy (restricted/locked)

`Room#post_policy` is an enum orthogonal to `min_role` (`app/models/room.rb`): it
gates *who can post*, not *who can enter*. `everyone` (any member), `restricted`
(channel leadership — an announcement room), `locked` (no one — a closed/read-only
discussion). The gate is the single source of truth `RoomPolicy#post?`, with related
gates `engage?` (react/edit-own/delete-own — frozen only when *locked*) and
`moderate?` (leadership soft-deletes anyone's message — works even in a locked room so
leaders can clean up). `MessagePolicy` delegates every message verb to these
messageable-level gates so post policy is never re-checked inline. A DB check
constraint bounds the enum range (`post_policy = ANY (ARRAY[0,1,2])`).

### 3.12 Channel management & danger zone

Channel admin lives under `namespace :admin` (`config/routes.rb`), gated by
`Admin::BaseController` to `ChannelPolicy#manage?` (owner OR admin). Within it,
member/role management, room listing, settings, and a **danger zone**
(`Admin::DangerZoneController`) for rename/archive/unarchive. The danger zone encodes
several security decisions:

- **Owner-only** policy methods (`rename?`, `archive?`, `unarchive?` = `owner?`) — a
  non-owner admin or moderator cannot reach them, layered *on top of* the namespace's
  `manage?` gate.
- **Re-authentication** on every mutating action: the owner must re-enter their
  password *and* type the channel name exactly. A single generic failure message for
  both factors — distinct errors would be a confirmation oracle for the password.
- **Re-auth is rate-limited** per `(account, channel)` (bcrypt runs each attempt) so a
  hijacked session can't brute-force the password here.
- **Archive is soft and reversible** (read-only, retained); hard deletion is disabled
  (`ChannelPolicy#destroy? = false`, fail-closed).

Bans (`BanMembership`/`UnbanMembership` services, `Ban` audit row + `Membership.status`
flip) trigger the realtime eviction described in §4.2.

### 3.13 Attachments & the file library

![File library grid for #General — images and document tiles with type tabs](images/file-library.png)
*File library: the room's "Files & resources" view aggregates all attachments into a filterable grid (tabs: All / Images / Documents / Audio). Image tiles show a preview thumbnail; document tiles show a type badge (PDF) with a download link.*

Three attachment families on `Message`, each a distinct design (`app/models/message.rb`):

- **Images** — `has_many_attached :images` with a `:display` variant
  (`resize_to_limit [1600,1600]`) generated **in a background job**
  (`ProcessMessageImagesJob`), never inline. GIFs are served as the original (variant
  generation would flatten/explode-cost animation).
- **Voice notes** — `has_one_attached :voice_note`, transcoded to a normalized MP3 by
  `TranscodeVoiceNoteJob` (off the request path), with a `voice_note_status` lifecycle
  (`pending`→`ready`/`failed`); the authoritative "is this really audio" check is
  `ffprobe`, which also strips any video track.
- **Documents** — `has_many_attached :documents`, a *separate* family with **no
  variant pipeline**, served **download-only** (forced attachment disposition, never
  inline) so a document can never be an XSS vector.

The unifying discipline: **all uploads are validated on actual bytes (magic numbers),
never the client-declared `content_type`/filename**, against a **positive allowlist**
that rejects HTML/SVG/JS. OOXML files (zip containers) are re-resolved with the
filename *only* when the bytes are genuinely a zip *and* the name carries an office
extension. Sizes and per-message counts are bounded (DoS levers). All attachment bytes
are served through **authorizing controllers** (`MessageImagesController`,
`MessageVoiceNotesController`, `MessageDocumentsController`) gated by the messageable's
`show?` — **not** Active Storage's bearer URLs (the same pattern as avatars/banners),
so access is always re-checked. The **file library** (`RoomFilesController` +
`RoomFilesPage`) is a read-only projection of the room's message attachments with the
same `RoomPolicy#show?` gate.

### 3.14 2FA, OAuth, sessions

**Sessions** are DB rows (`Session`), so each is individually revocable; the settings
UI lists them as devices and can revoke one or all-but-current. The Cable connection
authenticates off the *same* signed `session_id` cookie
(`ApplicationCable::Connection`).

**TOTP 2FA** (`TwoFactorAuthenticatable`, `rotp`) is opt-in for *password* login only
(OAuth login ignores it — the provider is the second factor). State is three columns:
`totp_secret` (**encrypted at rest** via a custom `EncryptedSecretType`),
`totp_enabled_at` (NULL = inactive), and `last_totp_step` (replay guard). Enrollment
is **two-phase**: a correct code persists the secret, but only an explicit
acknowledgement of the recovery codes flips `totp_enabled_at` — so a
persisted-but-not-activated secret never gates sign-in. Login uses a **pending-state**
pattern: a correct password with 2FA on does *not* start a session; it issues a
short-lived signed `:totp_challenge` token (no `Session` row, no cookie ⇒ zero app
access) and redirects to the challenge. The token embeds `last_totp_step`, so the
instant a code is accepted any outstanding challenge token stops verifying (self-
invalidating, same idiom as email confirmation). Verification honors ±1-step drift and
refuses any step `<= last_totp_step` (replay). **Recovery codes** are bcrypt-digested
(raw shown once), consumed by a single guarded UPDATE (race-safe).

Both login steps have **separate failure budgets** (`login-failures` vs
`totp-failures`) keyed by email, plus coarse per-IP `rate_limit` — so failed guesses
on the password step can never lock the TOTP step or vice-versa, and a valid password
always wins the first factor (clears its budget before the 2FA branch). The Rails
session is rotated at the anonymous→pending privilege change (fixation defense).

**OAuth** (`omniauth-google-oauth2`, `omniauth-linkedin-oauth2`) — request phase is
POST (CSRF-protected by `omniauth-rails_csrf_protection`), callback is GET. An
`Identity` links `(provider, uid)` to an account; `OmniauthAuthenticator` finds/creates
the account. An account must always retain at least one login method
(`Account#can_unlink_identity?`) so unlinking can't lock the user out.

### 3.15 The /api/v1 JSON API

The API is a "second door to the same logic." Its base controller
(`Api::V1::BaseController`) inherits `ActionController::API` (not
`ApplicationController`), so it carries no cookie session, no flash, no layouts, no
CSRF (there is no cookie to protect — the Bearer token is the only credential). The
decisive reuse: `authorize :account, through: :current_account`, where
`current_account` is the **token owner**, not a session — so every existing Action
Policy authorizes API requests with **zero duplication**, and `verify_authorized`
demands an explicit `authorize!` in every action.

Design choices, each with a clear rationale in the code:

| Concern | Decision | Rationale |
|---|---|---|
| Versioning | **Path** versioning (`/api/v1`) | Explicit and visible in logs (Slack/GitHub/Stripe style). |
| Auth | Bearer token only | No session/CSRF surface; token *is* the account. |
| Token storage | SHA-256 **digest** + plaintext public **prefix** | Raw never stored/re-displayed; prefix is an independent lookup id (leaks zero secret bits), safe in UI/logs/scanners. SHA-256 not bcrypt because the token is high-entropy machine-generated. |
| Token lookup | by prefix, then **timing-safe** digest compare | Never query by the secret-derived digest; `secure_compare` on equal-length hex. |
| Auth failures | **Neutral 401** for all (missing/malformed/unknown/revoked/expired) | The API must not be an oracle for which tokens exist or why one failed. |
| Scopes | `read`/`write`, write required for mutations | A narrowing *on top of* policies, never a replacement (`require_scope` → 403). |
| Pagination | Opaque **cursor** + `limit` (default 50, hard max 200) | Keyset, never OFFSET; a malformed cursor is a 400, never an enumeration oracle. |
| Errors | Uniform envelope `{ code, status, message }` | Consistent machine-readable contract. |
| Rate limiting | Per-token (read 300/min, write 60/min) + per-IP for unauth | Shared Redis store; emits `X-RateLimit-*`; fails open but **alerts**. |
| Not-found | JSON 404 envelope for any unmatched `/api/v1/*` | Never the HTML error page. |
| Serializers | Explicit projections (`app/serializers/api/v1/`) | The serializer *is* the contract; `body` is raw markdown (matches storage, no formatter/XSS surface); `display_name` injected by the caller (batched, no N+1). |

The same `CreateRoomMessage` pipeline backs `POST /api/v1/rooms/:id/messages`, so an
API post gets mentions, broadcast, unread fan-out, and offline notify; slash commands
run through the same dispatcher. Threads are exposed additively
(`?include_thread_replies=true`, an optional `parent_message_id`,
`GET /messages/:id/replies`). The OpenAPI spec at `swagger/v1/swagger.yaml` is
**generated from request specs** (rswag), so the published contract can't drift from
behavior; the docs are served at `/api-docs` (intentionally public — contract only, no
secrets), with the public spec mount constrained to the versioned path so a stray
draft can never leak.

### 3.16 Bot accounts & slash commands

A **bot** is a first-class `Account` with `bot = true`. There is no separate bot
identity system — a bot acts with its own account's permissions via a personal API
token. Bot posting is governed by the **per-channel `allow_bots` flag**, enforced
server-side in `CreateRoomMessage` on *every* path (the gate blocks the actor *type*,
not the access path — a human with their own token posts normally because they are
`bot = false`).

**Slash commands** (`SlashCommandDispatcher`) are intercepted at the **front** of the
creation pipeline by every entry point (room/DM composer, API), so recognition and
enforcement are server-side and identical across UI and API. The command set is a
**closed, in-code list** — explicitly *not* an extensible registry/webhook surface
(that would be a much larger attack surface). Two families: **content** commands
(`/shrug`, `/me`) produce a normal channel-visible message that runs through the same
pipeline (so `/me` in a locked room is rejected exactly like a post); **action**
commands (`/away`, `/active`, `/dnd`) mutate only the *sender's own* presence and
return a silent notice (never broadcast). The dispatcher's signature gives it no handle
on any account but the actor — a structural guarantee it can't touch another user.

### 3.17 Presence & status

Two distinct concepts (`DOMAIN.md`): **status** is user-*set* (an enum on Account:
online/away/dnd/offline); **technical presence** is live-connection tracking that
lives **only in Redis** (`app/services/presence.rb`). Presence is a per-account *set*
of live `PresenceChannel` subscription ids — a set, not a counter, so `SREM` is
idempotent and can never underflow into a phantom "online," and a TTL-expired tab
re-adds itself on the next heartbeat. Transitions return 1 only on empty→online /
online→empty, so "online"/"offline" broadcasts fire exactly once (no firehose). What
others *see* is the **effective status**: the user-set value overrides the technical
signal (`dnd`/`away` show through a live connection; user-set `offline` hides presence
entirely). Lookups are batched (one pipelined round-trip, capped at 500). The
fail-open vs fail-closed asymmetry (§1.3) lives here.

### 3.18 Onboarding, welcome, themes

- **Channel welcome** — an optional one-time `welcome_message` rendered through the
  same safe Markdown pipeline; dismissal sets `welcomed_at` on the member's *own*
  membership (self-service, scoped to `current_account`). An admin can re-show it to
  all members (`ResetChannelWelcomeJob` clears `welcomed_at`).
- **Themes** — a per-device color theme stored **cookie-only**
  (`Settings::AppearancesController`), so it needs no DB column and no account state —
  appropriate for a purely presentational, device-local preference.
- **My channels / favorites** — `favorited_at` on Membership (per-user star, partial
  index), surfaced by `MyChannelsController` and the rail (`RailChannels`).

---

## 4. Cross-cutting concerns

### 4.1 Authorization model

Authorization is the single most disciplined part of the codebase. Every access
decision flows through an **Action Policy** object (`app/policies/`), authorized
against `:account` (`ApplicationPolicy` wires `authorize :account`). `CLAUDE.md` makes
this a hard rule: *never* check ranks/roles inline in a view or controller. The
policies are structured so that each access rule has **exactly one definition**:

- `RoomPolicy#show?` (active membership + rank clears `min_role`) is the single source
  of truth for room access. `MessagePolicy#index?` delegates to it; `RoomChannel` and
  `ThreadChannel` call it at subscribe time; `MarkReadJob`, `FanOutUnreadJob`,
  `Message.searchable_by`, and `MessageRecipients` all reproduce the *same* boundary.
- `RoomPolicy#post?`/`engage?`/`moderate?`/`mention_everyone?` are the single sources
  for posting, engagement, moderation, and `@everyone`; `MessagePolicy` delegates every
  message verb to them so post policy / ranks are never re-checked inline.
- `ChannelPolicy#manage?` (owner/admin) gates the admin namespace; the danger zone
  adds owner-only methods on top.

The architectural payoff is that the **web app, the JSON API, and Action Cable all use
the same policies verbatim** — "a second door to the same logic." The API achieves
this by sourcing the policy subject from the token owner
(`authorize :account, through: :current_account`) instead of a session, so not one
authorization rule is duplicated for the API. `verify_authorized` (web and API) fails
the request if an action forgot to authorize; the few legitimately record-less actions
(`not_found`, boundary-scoped reads) opt out explicitly with `skip_verify_authorized`.
`relation_scope` blocks keep list filtering (rooms a member may enter, channels
visible, conversations participated in) inside the policy too — so even *list* queries
never inline a rank check.

A recurring defense-in-depth pattern: services and jobs **re-enforce** the boundary
rather than trusting that their caller authorized (e.g. `MarkReadJob#rank_clears_gate?`,
`FindOrCreateDirectConversation`'s block re-check). The controller authorizes; the
domain layer assumes nothing.

### 4.2 Real-time architecture

The real-time layer is Turbo Streams broadcast over Action Cable (Redis adapter,
logical DB `/1`). Five channels: `RoomChannel`, `ThreadChannel`, `ConversationChannel`,
`PresenceChannel`, `TypingChannel`. The governing principles:

- **Stream names are integer record ids**: `"room:#{id}"`, `"thread:#{root.id}"`,
  `"conversation:#{id}"`, and the per-account signed stream `"account:#{id}:unread"`.
  These are the **narrowest stream possible** — never a firehose. Per-room/per-thread
  scoping means a broadcast only reaches the few subscribers of that exact room/thread.
- **Authorization happens at subscribe time**, using the same `RoomPolicy#show?` etc.
  The channel callback does *only* authorize + `stream_from`. Crucially, the connection
  itself authenticates off the **same signed session cookie** the HTTP side uses
  (`ApplicationCable::Connection`), so there is no second auth system for sockets.
- **All rendering happens in the background job, not the channel callback** — the job
  renders a ViewComponent (the *same* component the initial page used) and broadcasts
  the resulting Turbo Stream. This keeps the realtime path cheap and reuses render
  logic.
- **The "DM-2 lesson":** the sender is included in the broadcast, so the POST response
  only needs to reset the composer — the sender's own message appears via the same
  broadcast path as everyone else's. One render path, not two.
- **Capped fan-out:** per-recipient broadcasts (unread badges, thread new-dots) are
  capped at 500 with logged truncation; the dropped recipients self-heal on the next
  render.

Because authorization is only checked at *subscribe* time, **access reductions must
actively evict live sockets**. This is handled by model callbacks enqueuing jobs:
`DisconnectAccountConnectionsJob` (ban/demotion/leave — drops *all* the account's
connections so they reconnect and re-authorize each room) and
`EvictRoomBelowMinRoleJob` (raising a room's `min_role` — disconnects members who no
longer clear the gate and resets their now-inaccessible unread counter). This
"authorize-at-subscribe + evict-on-reduction" pattern is the correct trade-off: it
keeps the hot subscribe path simple while still revoking access promptly.

### 4.3 Performance & scalability patterns

Scalability is a stated non-negotiable (`CLAUDE.md`), and the patterns are consistent
throughout:

- **Stateless app servers; shared state in Redis/PG.** No per-process state anywhere —
  presence, unread, rate limits, and cable pub/sub all live in shared Redis.
- **Keyset (cursor) pagination everywhere**, never `OFFSET`: timelines
  (`RoomMessagePage`, `ConversationMessagePage`), threads (`ThreadPanel`), search
  (`MessageSearch`), saved items, and the API (`Api::CursorPagination`) all keyset on
  `(created_at, id)` with `+1` look-ahead and matching composite indexes.
- **Counter caches / Redis counters instead of `COUNT(*)` on hot paths:**
  `Channel#memberships_count` (counter cache), `Message#replies_count`/`last_reply_at`
  (denormalized, atomically bumped), unread counts (Redis with DB-cursor backfill).
- **No N+1:** page services preload `includes(:reactions, author: …, mentions: :account)`
  and resolve display names / pins / saves in one batched query each; broadcast jobs and
  serializers inject batched data rather than querying per row.
- **FTS via GIN** on the generated `body_tsv` (partial, `WHERE deleted_at IS NULL`);
  **trigram (`pg_trgm`) GIN** on channel name for substring discovery (partial,
  public + non-archived only).
- **Online/index migrations:** index creation uses `algorithm: :concurrently` with
  `disable_ddl_transaction!` (e.g. `index_messages_body_tsv_concurrently`,
  `index_channels_name_and_popular_concurrently`, the thread indexes), and constraints
  are added then validated in a separate step (`validate_deferred_constraints`) — the
  standard zero-downtime "create NOT VALID, then VALIDATE concurrently" discipline that
  avoids locking high-volume tables (`messages`, `memberships`) during deploy.
- **Background everything heavy:** image variants, voice transcode, unread fan-out,
  email, eviction — all off the request path, on strict-priority Sidekiq queues so a
  slow batch never starves realtime work.

### 4.4 Security posture

The unifying theme is **server-side enforcement of everything; the UI is cosmetic.**
Concretely:

- **Anti-enumeration.** URLs use slugs (`Channel`, `Room`) and handles (`Account`),
  never sequential ids — and `Account.from_param!` *scopes the id fallback to
  handle-less accounts* so a handle-bearing account is reachable only by handle, never
  by id. Private resources return a **neutral 404, never a 403**
  (`ContextualErrors`): the same page serves "doesn't exist" and "no access," so the
  response never reveals existence. The API mirrors this — inaccessible / nonexistent /
  soft-deleted messages are *indistinguishable* (all 404), and all token-auth failures
  are an *indistinguishable* 401. Slugs are explicitly **not** a security mechanism —
  policies gate access; the slug is a readable URL key.
- **XSS pipeline.** Message bodies are stored raw and rendered through
  `MessageFormatter` with three layers: Redcarpet `filter_html`/`safe_links_only`, a
  Loofah allowlist sanitizer (no `<script>`/`<iframe>`/`on*`/`javascript:`), and Rouge
  emitting pre-escaped code spans. `@mentions` are injected *after* sanitization,
  walking text nodes only and skipping `<pre>/<code>/<a>` — and the injected markup is
  app-generated from a validated `[a-z0-9._-]` handle. The handle alphabet restriction
  is itself a security invariant for exactly this reason. Documents are served
  download-only; profile URLs are scheme-guarded (`http(s)` only, rejecting
  `javascript:`/`data:`).
- **Credential handling.** API tokens and recovery codes are stored as **digests only**
  (raw shown once); the API token prefix is an *independent* public lookup id that
  leaks zero secret bits. `totp_secret` and the link `shareable_token` are
  **encrypted at rest** (they must be recoverable; tokens that need only verification
  are hashed, not encrypted — a deliberate hash-vs-encrypt distinction). Token compare
  is timing-safe. Logs carry only request id + token prefix, never the raw token.
- **Brute-force / abuse limits.** Separate per-email login and TOTP budgets plus per-IP
  `rate_limit` on auth endpoints; danger-zone re-auth is throttled per `(account,
  channel)`; the API has per-token and per-IP limits. The rate-limit store fails open
  but **alerts loudly** (failing silent would disable brute-force protection).
- **CSRF / session hygiene.** Web uses CSRF protection (the API has no cookie so no
  CSRF surface; OAuth's POST request phase is CSRF-protected). The Rails session is
  rotated at privilege changes (login, anonymous→pending-2FA). The 500 error page is
  self-sufficient (no DB/session) because app state may be broken when it renders.
- **Defense-in-depth.** Bans flip a status *and* evict live sockets; access boundaries
  are re-enforced in jobs/services; uploads are validated on magic bytes against a
  positive allowlist; the public OpenAPI mount is path-constrained so a stray spec
  can't leak.

> **SSRF:** no outbound user-controlled URL fetching was found in the reviewed code
> (no link unfurling / webhook fetch), so there is no SSRF surface in this slice. If
> link previews or outbound webhooks are added later, an allowlist + IP-range guard
> would be required. **[author to confirm there is no outbound fetch elsewhere]**

### 4.5 Build methodology

The repository shows an explicit, documented **agent-driven build process**, worth a
brief process note. `CLAUDE.md` is a lean constitution (ubiquitous language, stack
choices, non-negotiable scalability/security rules, a "do NOT" list) backed by
**on-demand skills** (`.claude/skills/design-system`, `realtime`, `scalability`) loaded
only when relevant. Work proceeds in **vertical slices** (the code is littered with
slice tags — `THREADS-1/2/3`, `DM-2`, `THREADS-API`, `security M1`), each committed
separately, with plan-mode approval before execution and the human owning all commits
and the security review. The most visible artifact of this method is the **extraordinary
density of rationale comments** — nearly every non-obvious decision carries an inline
"why," which is what made this report's decision-level analysis possible from code
alone. Tests are intentionally minimal for the current phase (model validations +
authorization policies for sensitive actions), per the stated testing policy.

---

## 5. Design decisions index

The single most valuable page for an architect reader: every major decision, what it
buys, and what it costs. "Alternative rejected" is given where inferable from the code.

| # | Decision | Rationale (what it buys) | Trade-off / cost | Alternative rejected |
|---|---|---|---|---|
| 1 | `Message#messageable` polymorphic (`Room`/`Conversation`) | One model/pipeline for room + DM messages; reactions, mentions, pins, saves, threads, search, pagination written once | No DB FK on the polymorphic pair; one `messageable_type` branch per concern | Separate `RoomMessage`/`DirectMessage` tables |
| 2 | Single `CreateRoomMessage` pipeline (UI + API) | API bots are first-class posters (mentions, broadcast, unread, notify for free); no drift between paths | All post paths must go through it (out-of-band `create!` skips everything) | Per-controller orchestration |
| 3 | Unread = Redis counters + DB cursor source of truth | Send path & badge reads never `COUNT(*)`; self-healing on eviction | Cache must stay consistent with cursor; mentions are Redis-only (reset on eviction) | `COUNT(*)` per badge; DB-only counter column |
| 4 | `@everyone`/`@here` as a `mention_scope` flag, not N `Mention` rows | A single send stays cheap in a 1000-member channel; audience resolved dynamically from the boundary | Collective mentions have no durable per-recipient record | One `Mention` row per recipient (DB-killing fan-out) |
| 5 | Individual mentions as durable rows, resolved within `MessageRecipients` | Drives badge today + querying later; existence can't leak access | Send-time parse + insert cost (bounded) | Parse-on-render |
| 6 | One `MessageRecipients` boundary shared by fan-out + mentions + email + thread dots | You can never @-mention/notify someone the fan-out wouldn't reach | The boundary query runs on every send | Per-feature recipient logic (drift/leak risk) |
| 7 | Action Policy reused verbatim across web + API + Cable (subject = `:account`) | "Second door to the same logic"; zero authz duplication for the API | Policies must stay record-shaped and controller-driven | Duplicate API authz; couple authz to the auth library |
| 8 | Threads single-level (root + flat replies) | Simple model, bounded UI, no recursive queries | No deep nesting (a product limit) | Nested reply tree |
| 9 | Thread replies excluded from room unread; own "new" signal | Room badge stays meaningful; `last_read_message_id` not polluted | Two guards (hot `FanOutUnreadJob` + cold `NavUnread`) must agree | Counting replies in room unread |
| 10 | `ThreadRead` DB marker, not a Redis per-thread counter | Keeps room unread untouched; cheap "new" check | Per-`(account, root)` row | Redis per-thread unread |
| 11 | Authorize Cable at subscribe time; evict on access reduction | Cheap subscribe path | Ban/demote/raise-min_role must enqueue eviction jobs | Re-authorize every broadcast |
| 12 | Stream names on integer ids, narrowest scope | Fan-out reaches only relevant subscribers | Per-recipient streams for personal signals | A single firehose stream |
| 13 | Render in background jobs, not channel callbacks | Realtime path stays cheap; reuses ViewComponents | Slight delivery latency (acceptable) | Render in the channel callback |
| 14 | Neutral 404 for private resources (web + API), never 403 | Anti-enumeration: response never reveals existence | Slightly less precise client errors | 403 (leaks existence) |
| 15 | Slugs/handles in URLs, id fallback scoped to handle-less accounts | Readable, non-enumerable URLs; rename-safe (slug fixed on create) | Slug uniqueness/generation logic | Sequential ids in URLs |
| 16 | Slug is cosmetic; policies gate access | Clear separation: URL key vs. access control | Must remember the slug grants nothing | Treating slug as a capability |
| 17 | API tokens & recovery codes stored as digests; raw shown once | DB compromise yields no usable credential | No re-display (must re-mint) | Storing reversible tokens |
| 18 | API token prefix = independent public lookup id | Safe in UI/logs/scanners; fast indexed lookup; leaks zero secret bits | Two random segments per token | Prefix = slice of the secret (leaks bits) |
| 19 | SHA-256 for tokens, bcrypt for recovery codes/passwords | Work-factor only where entropy is low (human input) | Two hashing schemes | bcrypt everywhere (needless cost on high-entropy tokens) |
| 20 | `totp_secret` / link token encrypted; verify-only tokens hashed | Recoverable secrets encrypted; verify-only ones hashed (hash-vs-encrypt distinction) | Two storage treatments | Encrypt everything / hash everything |
| 21 | Two-phase TOTP enrollment + pending-state login token | A persisted-but-unactivated secret never gates login; password step grants zero access until 2FA | More login states to manage | Single-step enrollment; full session before 2FA |
| 22 | Separate login vs TOTP failure budgets; password always wins factor 1 | Guesses on one step can't lock the other; owner never locked out by attacker guesses | More rate-limit keys | One shared budget |
| 23 | Room `min_role` (access) and `post_policy` (posting) orthogonal | Announcement room ≠ leadership-only room — independent config | Two enums to reason about | One combined gate |
| 24 | Soft delete (messages), soft archive (channels), audit `Ban` | Tombstone/audit trail; reversible; restorable | Rows retained; `kept` scope/filters everywhere | Hard delete |
| 25 | 1:1 DM dedup via unique index, not model validation | Race-safe (`RecordNotUnique` → re-fetch winner) | Relies on rescuing the DB error | Uniqueness validation (turns race into error) |
| 26 | Block = directed-contact only, one-directional, silent | Stops DMs/@-pings without making the user invisible in rooms | Not a symmetric "mute"/"ignore" | Full mutual invisibility |
| 27 | Counter caches + denormalized thread counters, atomic bumps | No `COUNT(*)` on hot reads; race-safe via `update_all` | Denormalized values must be maintained | `COUNT(*)` per render |
| 28 | Keyset pagination everywhere (incl. API), `+1` look-ahead | Stable, index-backed, scales past deep pages | No random-page jumps | `OFFSET` pagination |
| 29 | Uploads validated on magic bytes + positive allowlist; docs download-only | Rejects spoofed/XSS payloads; no inline doc rendering | Magic detection + OOXML re-resolution complexity | Trusting client `content_type`/filename |
| 30 | Markdown sanitized with allowlist; mentions injected post-sanitize | Treats body as hostile input; XSS-safe | Multi-stage render | Trusting Markdown output |
| 31 | Redis split into 4 roles on distinct DBs/pools; explicit degradation | Workloads can't starve/collide; a Redis hiccup degrades, doesn't crash | More connection config | One shared Redis instance/pool |
| 32 | Presence as a Redis set (not counter); fail-open vs fail-closed asymmetry | Idempotent, no underflow; safe default per use (offline render vs. email gate) | TTL/heartbeat machinery | Integer counter (underflow risk) |
| 33 | Sidekiq strict-priority queues (`realtime > default > mailers`) | Slow media/email never starves realtime | Manual queue placement per job | Weighted queues |
| 34 | Path API versioning, Bearer-only, `ActionController::API` base | Visible in logs; no cookie/CSRF surface | A second base controller stack | Header versioning; share `ApplicationController` |
| 35 | OpenAPI generated from request specs; public docs path-constrained | Contract can't drift from behavior; no stray spec leak | Spec depends on passing specs | Hand-written spec |
| 36 | Bot = `Account` flag + own token; per-channel `allow_bots` gate in pipeline | No separate bot identity system; gate blocks actor *type* on every path | Bot actions limited to the account's own perms | A separate bot/integration subsystem |
| 37 | Slash commands = closed in-code set, intercepted front-of-pipeline | Server-side, identical UI/API; no extensible-registry attack surface | Not extensible by integrators | A plugin/webhook command registry |
| 38 | Rails-native + Redis over Solid* defaults | Reuses already-required Redis; mature Sidekiq | Operates a Redis dependency | Solid Queue/Cable/Cache |
| 39 | Themes cookie-only (no DB) | Device-local presentational pref needs no account state | Not synced across devices | Per-account theme column |
| 40 | Invitations: no role column; email tokens digest-only, link tokens encrypted | Structural escalation guard; email link never stored | Two token treatments | Role-bearing invites |

---

### Document status

- **Sections:** Executive summary; TOC; (1) Macro architecture; (2) Data model;
  (3) Feature deep-dives (18 sub-features); (4) Cross-cutting concerns; (5) Design
  decisions index.
- **Diagrams:** 9 Mermaid diagrams — 1 component flowchart, 4 sequence diagrams
  (request, real-time, thread reply, unread fan-out), 1 mentions flowchart, and
  3 ERDs (messaging core, accounts/auth, channels/membership).
- **Items flagged for the author:** SSRF surface (§4.4 — confirm there is no outbound
  user-controlled URL fetch anywhere outside the reviewed slice).

Everything else in this report is inferred directly from the code and its inline
rationale comments; where a comment stated the rationale explicitly it has been
preserved and attributed to the relevant source file.
