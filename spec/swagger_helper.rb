# frozen_string_literal: true

require "rails_helper"

# Single source for everything in the OpenAPI document that is NOT path-specific:
# the info block (incl. the versioning policy + out-of-scope notes that render in the
# UI), the Bearer security scheme, and the reusable component schemas. The per-path
# operations live in spec/requests/api/v1/*_doc_spec.rb and are stitched in by
# `rake rswag:specs:swaggerize`.
#
# The component schemas mirror the serializers in app/serializers/api/v1/ EXACTLY
# (key sets are pinned by the "exposes only the whitelisted fields" specs). Because
# each documented response declares `schema "$ref" => ...`, run_test! validates the
# real response against these schemas — so a serializer change that isn't reflected
# here fails the build. That is what keeps the docs honest.
RSpec.configure do |config|
  config.openapi_root = Rails.root.join("swagger").to_s

  # Rendered at the top of the Swagger UI. Markdown. Holds the contract policy so the
  # rules travel WITH the docs, not in a README a consumer never opens.
  api_description = <<~MARKDOWN
    JSON API for Quorum (a team-chat application). All endpoints are under `/api/v1`
    and require a Bearer token (`Authorization: Bearer qrm_…`). Responses are JSON.

    ## Envelopes

    - **Success (single):** `{ "data": { … } }`
    - **Success (list):** `{ "data": [ … ], "next_cursor": "<opaque>"|null }`
    - **Error:** `{ "error": { "code": "<machine_token>", "message": "<human text>", "details": [ … ]? } }`

    The error `code` is stable and machine-readable; `message` is for humans and may
    change. `details` (an array of `{ "field", "code" }`) appears only on validation
    errors (422).

    ## Authentication & scopes

    Tokens carry a coarse scope: `read` (GET/HEAD) or `write` (mutations). `write`
    implies `read`. A token lacking the required scope gets `403 forbidden`.

    Inaccessible resources return a neutral `404 not_found` on reads (indistinguishable
    from a missing resource — no enumeration oracle); denied mutations return `403`.

    ## Pagination

    List endpoints use **opaque keyset cursors**, never offsets. Send `limit`
    (default 50, max 200) and the `cursor` from the previous page's `next_cursor`.
    A `next_cursor` of `null` means the last page. Do not parse the cursor — it is opaque.

    ## Rate limiting

    Every authenticated response carries `X-RateLimit-Limit`, `X-RateLimit-Remaining`,
    and `X-RateLimit-Reset` (Unix epoch). On `429 rate_limited` a `Retry-After`
    (seconds) header is also set. Budgets are per token, per minute: 300 reads, 60 writes.

    ## Versioning policy

    The API is **path-versioned** (`/api/v1`). The contract distinguishes two kinds of
    change:

    - **Additive (NON-breaking, no version bump):** a new endpoint, a new optional
      request parameter, or a new field in a response. **Clients MUST ignore unknown
      fields** so additive changes don't break them.
    - **Breaking (new version, `/api/v2`):** removing or renaming a field, changing a
      field's type or meaning, making an optional parameter required, or changing the
      error envelope. A breaking change is never shipped into `v1`.

    ## Out of scope for v1 (deliberately deferred)

    - **OAuth2 authorization-code flow** — Bearer personal-access tokens cover v1's
      programmatic use; third-party delegated auth is a later concern.
    - **DM / Conversation endpoints** — only Channel Rooms are exposed for now.
    - **File / image upload** — message bodies are text-only over the API (no
      Active Storage multipart yet).
    - **Realtime / WebSocket** — live delivery is Action Cable, a separate transport,
      not part of this REST contract.
    - **Granular per-resource scopes** — coarse `read`/`write` only for v1.
    - **`Idempotency-Key` on writes** — planned (POST message/reaction are already
      effectively idempotent), but the header is not yet honoured.
  MARKDOWN

  config.openapi_specs = {
    "v1/swagger.yaml" => {
      openapi: "3.0.3",
      info: {
        title: "Quorum API",
        version: "v1",
        description: api_description
      },
      servers: [
        { url: "http://localhost:3000", description: "Local development" }
      ],
      security: [ { bearer_auth: [] } ],
      components: {
        securitySchemes: {
          bearer_auth: {
            type: :http,
            scheme: :bearer,
            description: "API token issued in the app. Send as `Authorization: Bearer qrm_…`."
          }
        },
        schemas: {
          # ---- Error envelope ------------------------------------------------------
          Error: {
            type: :object,
            properties: {
              error: {
                type: :object,
                properties: {
                  code: { type: :string, example: "not_found" },
                  message: { type: :string, example: "Resource not found." },
                  details: {
                    type: :array,
                    description: "Present only on validation errors (422).",
                    items: {
                      type: :object,
                      properties: {
                        field: { type: :string, example: "emoji" },
                        code: { type: :string, example: "not_in" }
                      },
                      required: %w[field code]
                    }
                  }
                },
                required: %w[code message]
              }
            },
            required: %w[error]
          },

          # ---- Resources (mirror app/serializers/api/v1/*) -------------------------
          Account: {
            type: :object,
            properties: {
              id: { type: :integer, example: 1 },
              account_name: { type: :string, example: "alice" },
              email: { type: :string, example: "alice@example.com" },
              status: { type: :string, enum: %w[online away dnd offline], example: "online" },
              created_at: { type: :string, format: "date-time" }
            },
            required: %w[id account_name email status created_at],
            additionalProperties: false
          },
          Channel: {
            type: :object,
            properties: {
              id: { type: :integer, example: 1 },
              name: { type: :string, example: "General" },
              slug: { type: :string, example: "general" },
              visibility: { type: :string, enum: %w[public private], example: "public" },
              description: { type: :string, nullable: true, example: "Welcome to General!" },
              members_count: { type: :integer, example: 42 }
            },
            required: %w[id name slug visibility description members_count],
            additionalProperties: false
          },
          Room: {
            type: :object,
            properties: {
              id: { type: :integer, example: 5 },
              name: { type: :string, example: "announcements" },
              slug: { type: :string, example: "announcements" },
              post_policy: { type: :string, enum: %w[everyone restricted locked], example: "everyone" },
              min_role: { type: :string, nullable: true, enum: [ "member", "moderator", "admin", nil ], example: nil }
            },
            required: %w[id name slug post_policy min_role],
            additionalProperties: false
          },
          Message: {
            type: :object,
            properties: {
              id: { type: :integer, example: 99 },
              body: { type: :string, description: "Raw Markdown (never server-rendered HTML).", example: "**hello**" },
              author: {
                type: :object,
                properties: {
                  id: { type: :integer, example: 2 },
                  account_name: { type: :string, example: "alice" },
                  display_name: {
                    type: :string, nullable: true,
                    description: "Per-channel Membership name; null if the author left the channel.",
                    example: "Alice (Dev)"
                  }
                },
                required: %w[id account_name display_name],
                additionalProperties: false
              },
              created_at: { type: :string, format: "date-time" },
              edited_at: { type: :string, format: "date-time", nullable: true },
              parent_message_id: {
                type: :integer, nullable: true,
                description: "Threads (single-level): null for a root/main-stream message, " \
                             "set to the root's id for a reply.",
                example: nil
              },
              reply_count: {
                type: :integer,
                description: "Number of replies in this message's thread. Real count on a root; " \
                             "always 0 on a reply (a reply never accrues its own replies).",
                example: 3
              }
            },
            required: %w[id body author created_at edited_at parent_message_id reply_count],
            additionalProperties: false
          },
          Reaction: {
            type: :object,
            properties: {
              id: { type: :integer, example: 1 },
              emoji: { type: :string, example: "👍" },
              message_id: { type: :integer, example: 99 },
              account_id: { type: :integer, example: 2 },
              created_at: { type: :string, format: "date-time" }
            },
            required: %w[id emoji message_id account_id created_at],
            additionalProperties: false
          },

          # ---- Success envelopes ---------------------------------------------------
          AccountEnvelope: {
            type: :object,
            properties: { data: { "$ref" => "#/components/schemas/Account" } },
            required: %w[data]
          },
          ChannelEnvelope: {
            type: :object,
            properties: { data: { "$ref" => "#/components/schemas/Channel" } },
            required: %w[data]
          },
          ChannelListEnvelope: {
            type: :object,
            properties: {
              data: { type: :array, items: { "$ref" => "#/components/schemas/Channel" } },
              next_cursor: { type: :string, nullable: true, description: "Opaque cursor for the next page, or null on the last page." }
            },
            required: %w[data next_cursor]
          },
          RoomListEnvelope: {
            type: :object,
            properties: {
              data: { type: :array, items: { "$ref" => "#/components/schemas/Room" } },
              next_cursor: { type: :string, nullable: true }
            },
            required: %w[data next_cursor]
          },
          MessageEnvelope: {
            type: :object,
            properties: { data: { "$ref" => "#/components/schemas/Message" } },
            required: %w[data]
          },
          MessageListEnvelope: {
            type: :object,
            properties: {
              data: { type: :array, items: { "$ref" => "#/components/schemas/Message" } },
              next_cursor: { type: :string, nullable: true }
            },
            required: %w[data next_cursor]
          },
          ReactionEnvelope: {
            type: :object,
            properties: { data: { "$ref" => "#/components/schemas/Reaction" } },
            required: %w[data]
          },

          # ---- Request bodies ------------------------------------------------------
          MessageInput: {
            type: :object,
            properties: {
              message: {
                type: :object,
                properties: {
                  body: { type: :string, example: "hello world" },
                  parent_message_id: {
                    type: :integer, nullable: true,
                    description: "Optional (threads). Omit for a main-stream message; set to a " \
                                 "ROOT message's id in this room to post a reply. A non-existent / " \
                                 "foreign-room / non-root id is rejected (404); a deleted root is 422.",
                    example: nil
                  }
                },
                required: %w[body]
              }
            },
            required: %w[message]
          },
          ReactionInput: {
            type: :object,
            properties: { emoji: { type: :string, example: "👍" } },
            required: %w[emoji]
          }
        }
      },
      paths: {}
    }
  }

  config.openapi_format = :yaml
end
