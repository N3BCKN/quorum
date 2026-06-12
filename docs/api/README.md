# Quorum JSON API (v1)

A small, versioned JSON API over the Quorum chat domain. The **contract is
generated from passing request specs** (rswag), so the documentation cannot drift
from the implementation — if the API changes, the specs fail until the OpenAPI
document is regenerated.

- **Spec source of truth:** `spec/requests/api/v1/*_doc_spec.rb` +
  `spec/swagger_helper.rb` (component schemas mirror the serializers in
  `app/serializers/api/v1/`).
- **Generated artifact:** `swagger/v1/swagger.yaml` (OpenAPI 3.0.3).
- **Browsable docs:** `GET /api-docs` (public — Swagger UI). The versioning policy
  and out-of-scope notes below also render at the top of that page (they live in
  the OpenAPI `info.description`).

## Regenerating the spec

```sh
RAILS_ENV=test bundle exec rake rswag:specs:swaggerize
```

This re-runs the rswag contract specs and rewrites `swagger/v1/swagger.yaml`.
Commit the regenerated file alongside the code change that caused it.

## At a glance

| Method | Path | Scope | Notes |
| ------ | ---- | ----- | ----- |
| GET | `/api/v1/me` | read | Token owner's account |
| GET | `/api/v1/channels` | read | List (cursor paginated) |
| GET | `/api/v1/channels/{id}` | read | Show (neutral 404 if inaccessible) |
| GET | `/api/v1/channels/{id}/rooms` | read | Rooms the caller may enter |
| GET | `/api/v1/rooms/{room_id}/messages` | read | History (cursor paginated, newest-first) |
| POST | `/api/v1/rooms/{room_id}/messages` | write | Post a message |
| GET | `/api/v1/messages/{id}` | read | Show one message |
| POST | `/api/v1/messages/{message_id}/reactions` | write | Add a reaction (idempotent) |
| DELETE | `/api/v1/messages/{message_id}/reactions/{emoji}` | write | Remove a reaction (idempotent) |

### Conventions

- **Auth:** `Authorization: Bearer qrm_…`. No cookies/session.
- **Envelopes:** success `{ "data": … }`; lists add `"next_cursor"`; errors
  `{ "error": { "code", "message", "details"? } }` with a stable machine `code`.
- **Pagination:** opaque keyset `cursor` + `limit` (default 50, max 200); never offsets.
- **Rate limits:** per token/minute — 300 reads, 60 writes. Every authenticated
  response carries `X-RateLimit-Limit/Remaining/Reset`; `429` adds `Retry-After`.
- **Anti-enumeration:** an inaccessible resource returns the same neutral `404` as
  a missing one on reads; denied mutations return `403`.

## Versioning policy

The API is **path-versioned** (`/api/v1`). Two classes of change:

- **Additive — NON-breaking, no version bump.** A new endpoint, a new *optional*
  request parameter, or a new field in a response. **Clients MUST ignore unknown
  fields**, so adding a field never breaks a conformant client.
- **Breaking — new version (`/api/v2`).** Removing or renaming a field, changing a
  field's type or meaning, making an optional parameter required, or changing the
  error envelope. A breaking change is never shipped into `v1`; `v1` and `v2` would
  run side by side during a deprecation window.

## Out of scope for v1 (deliberately deferred)

These are intentional omissions, not gaps — each has a short rationale so the
boundary of the contract is explicit:

- **OAuth2 authorization-code flow** — Bearer personal-access tokens cover v1's
  programmatic/server-to-server use; third-party delegated auth is a later concern.
- **DM / Conversation endpoints** — only Channel Rooms are exposed for now; DMs
  carry a different access model (blocking, group membership) worth its own slice.
- **File / image upload** — message bodies are text-only over the API; Active
  Storage multipart and variant generation are deferred.
- **Realtime / WebSocket** — live delivery is Action Cable, a separate transport;
  this REST contract covers request/response only.
- **Granular per-resource scopes** — coarse `read`/`write` only for v1; finer
  scopes (e.g. `messages:write`) can be added additively later.
- **`Idempotency-Key` on writes** — planned. POST message/reaction are already
  effectively idempotent (reactions converge; a retry is safe), but an explicit
  client-supplied idempotency key needs a race-safe store and is not yet honoured.
