---
name: scalability
description: This skill should be used when making decisions that affect performance or scale in the Slack-clone — database queries and indexing, pagination of messages, Action Cable fan-out, caching, background job design, or any code path touching high-volume tables (messages, reactions, memberships). It defines the project's scalability rules and patterns.
---

# Scalability patterns

Design assumption: app servers are **stateless** and scale horizontally; all
shared state is in PostgreSQL or Redis. Hot tables are `messages`, `reactions`,
`memberships`, and any presence/read-state structures.

## Database

- Index every foreign key, and every column used in `WHERE`, `ORDER BY`, or
  uniqueness. Add composite indexes that match real query shapes (e.g.
  `messages (room_id, created_at, id)` for room timelines).
- Add the index in the **same migration** that introduces the query pattern.
  Use concurrent index creation for indexes added to large existing tables.
- No N+1. Use `includes`/`preload`/`eager_load` deliberately; verify with the
  query log on the relevant action.
- Avoid `COUNT(*)` on hot paths. Use **counter caches** (member counts, reaction
  counts) or Redis counters for unread badges.

## Reading messages (the central hot path)

- **Cursor / keyset pagination**, never `OFFSET`. Page by `(created_at, id)`
  using a `WHERE (created_at, id) < (?, ?)` predicate against the composite index.
- Load a bounded window (e.g. 50) on first paint; older messages load on scroll.
- Never instantiate a full room/conversation history in memory.

## Caching

- Cache rendered ViewComponents / fragments where the same output is reused
  (message rows are good candidates). Key caches on the record + updated_at so
  edits/reactions bust them correctly.
- Use Rails low-level cache (Redis) for expensive derived data (e.g. a Channel's
  member list with ranks) with explicit invalidation on membership changes.

## Background work (Sidekiq)

- Anything that is not needed to render the immediate response goes to a job:
  image variant generation, mention notifications, email invitations, search
  indexing, fan-out.
- Jobs must be **idempotent** (safe to retry) and operate on IDs, not serialized
  objects. Keep payloads small.
- Separate queues by latency class (e.g. `realtime`, `default`, `mailers`) so a
  slow batch never starves message-adjacent work.

## Real-time fan-out

- Broadcast to the narrowest stream (see `realtime` skill). For a message that
  must reach many subscribers, the broadcast itself is one Turbo Stream to one
  Room/Conversation stream — Action Cable handles the per-client delivery.
- Do the DB/render work in the triggering job, never inside the Action Cable
  callback path.

## When unsure

Prefer the design that keeps a single message-send cheap and bounded, even if it
costs more setup. Flag any feature whose naive implementation would scan or load
an unbounded slice of a hot table.
