# CLAUDE.md — Slack-clone (Rails 8 monolith)

A real-time team-chat application. Keep this file lean; deep procedures live in
`.claude/skills/`. Run `/memory` to see what is loaded.

## Domain language (ubiquitous language — use these exact terms)

- **Account** — a person's global identity. Has `account_name` (global handle),
  email, and authentication. One Account, many Memberships.
- **Channel** — a top-level space an Account can join. Either **public**
  (searchable) or **private** (join only via invitation link or email invite).
  Created and managed by Channel admins. (Maps loosely to a Slack *workspace*.)
- **Membership** — join model between Account and Channel. **Carries the
  Account's per-channel `display_name` and their Rank.** This is the source of
  the rule below.
- **Rank / Role** — a Membership's permission level within a Channel
  (e.g. member, moderator, admin). Granted by a Channel admin. Drives
  authorization (room access, bans, channel management).
- **Room** — a sub-space *inside* a Channel where messages happen. (Maps
  loosely to a Slack *channel*.) A Room can be **rank-restricted**.
- **Message** — belongs to a Room. May carry **image attachments** (Active Storage).
- **DirectMessage / Conversation** — private 1:1 or group chat between Accounts,
  outside any Channel. Also supports **image attachments**.
- **Reaction** — an emoji reaction on a Message.
- **Mention** — an `@account` reference inside a Message.
- **Invitation** — link- or email-based, used to join a private Channel.
- **Ban** — an Account barred from a Channel by an admin.
- **Status** — user-*set* presence: `online | away | dnd | offline`. Distinct
  from *technical* presence (live connection tracking), which lives in Redis.

> **CRITICAL NAMING RULE:** `Account#account_name` (global) is NOT the same as
> `Membership#display_name` (per-Channel). Never conflate them. A user can show
> a different name in each Channel. Always be explicit about which one you mean.

## Commands

- Run app: `bin/dev` (Procfile: rails server + Tailwind watch + Sidekiq)
- Console: `bin/rails console`
- Migrate: `bin/rails db:migrate` (NEVER hand-edit `db/schema.rb`)
- Tests: `bundle exec rspec` (see Testing policy below — minimal for now)
- Lint: `bundle exec rubocop -A` (auto-runs on `.rb` edits via a hook)
- Security scan: `bundle exec brakeman`

## Stack & library choices (use these; do not substitute)

- **Rails 8** monolith, ERB views, **Hotwire (Turbo + Stimulus)**.
- **Auth**: Rails 8 native authentication (session-based) + **OmniAuth** for
  Google and LinkedIn. NOT Devise.
- **Authorization**: **Action Policy** (`app/policies/`). NEVER check ranks/roles
  inline in views or controllers — always go through a policy.
- **UI**: **ViewComponent** (`app/components/`) for reusable UI. Use partials
  only for trivial, non-reused snippets.
- **Real-time**: **Turbo Streams broadcast over Action Cable** (Redis adapter).
  See the `realtime` skill before touching any channel/broadcast.
- **Background jobs**: **Sidekiq** (Redis). Heavy work (image processing, email,
  notifications, fan-out) goes to a job — never block the request.
- **Uploads**: **Active Storage** for image attachments in both Room messages
  and DirectMessages. Generate variants in a background job, not inline.
- **DB**: PostgreSQL. **Redis** for Action Cable, Sidekiq, and presence.
- Domain operations spanning >1 step or >1 model go in a **service object**
  (`app/services/`), not in the controller.

## Performance & scalability (non-negotiable)

This product is designed to scale horizontally. Default to these; the
`scalability` skill has the detail.

- App servers are **stateless** — no per-process state; shared state in Redis/PG.
- **Always index foreign keys** and any column used in a `WHERE`/`ORDER BY`.
- **No N+1 queries.** Use `includes`/`preload`. Assume `messages`, `reactions`,
  `memberships` are high-volume tables.
- **Never load a full message history.** Paginate Room/DM messages with
  **cursor-based** pagination (keyset on `(created_at, id)`), not `OFFSET`.
- Counts that are read often (e.g. unread/member counts) use **counter caches**
  or Redis counters, not `COUNT(*)` on hot paths.
- Action Cable broadcasts target the **narrowest stream possible** (per Room /
  per Conversation), never a firehose.

## Testing policy (current phase: MINIMAL)

We are early. Do **not** write exhaustive specs. Cover only:
- model validations and critical associations,
- authorization policies (Action Policy) for sensitive actions
  (channel management, bans, rank changes, private-room access).
Skip controller/request/system specs for now unless explicitly asked.

## Do NOT

- Hand-edit `db/schema.rb` or `config/credentials` / `master.key` (hooks block these).
- Add a gem without asking first.
- Put business logic in controllers or models that should be a service object.
- Bypass Action Policy.
- Introduce Solid Queue / Solid Cable / Solid Cache — we use Sidekiq/Redis.

## Skills (loaded on demand)

- `design-system` — building/changing any UI, porting the HTML/CSS template,
  visual verification.
- `realtime` — Action Cable channels, Turbo Stream broadcasts, presence.
- `scalability` — query/index/pagination/caching/fan-out decisions.

## Workflow

- Use **plan mode** for each feature; get the plan approved before executing.
- Work in **vertical slices**; commit per slice with a clear message.
- `/clear` between unrelated features to keep context clean.


## Git — NO committing (hard rule)

- Never perform `git commit`, `git add ... && commit`, `git merge`, `git push`, `git rebase`, or any operation that changes Git history/state — neither on your own, nor"incidentally," nor at the end of a slice. Commitment is ONLY the user's responsibility.
- When finished: leave changes as uncommitted in the working tree, list changed/new files, and stop. The user will review the diff and decide what and when to commit.
- If you think a commit is necessary, ASK and wait for explicit permission. No approval = no commit.

## Screenshots — storage location (hard rule)

All screenshots (visual-qa captures, browser snapshots, any image written during a
run) go in `.claude/screenshots/`. Never write them to the project root or any
app/source directory. Create `.claude/screenshots/` if it does not exist.

When reading or comparing screenshots, read them from `.claude/screenshots/`.
Treat that directory as scratch: do not commit its contents (it should be
gitignored), and clean up stray screenshots from previous runs there rather than
leaving them in the repo.