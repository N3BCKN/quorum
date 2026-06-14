# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_06_14_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "accounts", force: :cascade do |t|
    t.string "account_name"
    t.text "bio"
    t.integer "birth_year"
    t.boolean "bot", default: false, null: false
    t.datetime "created_at", null: false
    t.string "custom_status"
    t.string "email", null: false
    t.datetime "email_confirmed_at"
    t.string "github_url"
    t.bigint "last_totp_step"
    t.string "linkedin_url"
    t.string "location"
    t.jsonb "notification_preferences", default: {}, null: false
    t.string "password_digest"
    t.integer "status", default: 3, null: false
    t.string "timezone"
    t.datetime "totp_enabled_at"
    t.string "totp_secret"
    t.datetime "updated_at", null: false
    t.string "website_url"
    t.index ["account_name"], name: "index_accounts_on_account_name", unique: true
    t.index ["email"], name: "index_accounts_on_email", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "api_tokens", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at"
    t.datetime "last_used_at"
    t.string "name", null: false
    t.datetime "revoked_at"
    t.string "scopes", default: ["read"], null: false, array: true
    t.string "token_digest", null: false
    t.string "token_prefix", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_api_tokens_on_account_id"
    t.index ["token_digest"], name: "index_api_tokens_on_token_digest", unique: true
    t.index ["token_prefix"], name: "index_api_tokens_on_token_prefix"
  end

  create_table "bans", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "banned_by_id"
    t.bigint "channel_id", null: false
    t.datetime "created_at", null: false
    t.text "reason"
    t.datetime "updated_at", null: false
    t.index ["channel_id", "account_id"], name: "index_bans_on_channel_id_and_account_id"
  end

  create_table "blocks", force: :cascade do |t|
    t.bigint "blocked_account_id", null: false
    t.bigint "blocker_account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blocked_account_id"], name: "index_blocks_on_blocked_account_id"
    t.index ["blocker_account_id", "blocked_account_id"], name: "index_blocks_on_blocker_account_id_and_blocked_account_id", unique: true
  end

  create_table "channels", force: :cascade do |t|
    t.boolean "allow_bots", default: true, null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.text "description"
    t.integer "memberships_count", default: 0, null: false
    t.string "name", null: false
    t.bigint "owner_id", null: false
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.integer "visibility", default: 0, null: false
    t.text "welcome_message"
    t.index ["archived_at"], name: "index_channels_on_archived_at"
    t.index ["memberships_count"], name: "index_channels_on_popular", order: :desc, where: "((visibility = 0) AND (archived_at IS NULL))"
    t.index ["name"], name: "index_channels_on_name_trgm", opclass: :gin_trgm_ops, where: "((visibility = 0) AND (archived_at IS NULL))", using: :gin
    t.index ["owner_id"], name: "index_channels_on_owner_id"
    t.index ["slug"], name: "index_channels_on_slug", unique: true
    t.index ["visibility"], name: "index_channels_on_visibility"
  end

  create_table "conversation_participants", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.datetime "created_at", null: false
    t.bigint "last_read_message_id"
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversation_participants_on_account_id"
    t.index ["conversation_id", "account_id"], name: "idx_on_conversation_id_account_id_4469c60b7a", unique: true
  end

  create_table "conversations", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "kind", default: 0, null: false
    t.string "participants_key"
    t.datetime "updated_at", null: false
    t.index ["participants_key"], name: "index_conversations_on_participants_key", unique: true
  end

  create_table "identities", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.string "provider", null: false
    t.string "uid", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_identities_on_account_id"
    t.index ["provider", "uid"], name: "index_identities_on_provider_and_uid", unique: true
  end

  create_table "invitations", force: :cascade do |t|
    t.datetime "accepted_at"
    t.bigint "accepted_by_id"
    t.bigint "channel_id", null: false
    t.datetime "created_at", null: false
    t.string "email"
    t.datetime "expires_at", null: false
    t.bigint "inviter_id", null: false
    t.integer "max_uses", default: 1, null: false
    t.string "shareable_token"
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.integer "uses_count", default: 0, null: false
    t.index ["accepted_by_id"], name: "index_invitations_on_accepted_by_id"
    t.index ["channel_id"], name: "index_invitations_on_channel_id"
    t.index ["inviter_id"], name: "index_invitations_on_inviter_id"
    t.index ["token_digest"], name: "index_invitations_on_token_digest", unique: true
    t.check_constraint "email IS NULL OR max_uses = 1", name: "invitations_email_single_use"
    t.check_constraint "max_uses >= 1", name: "invitations_max_uses_positive"
    t.check_constraint "uses_count <= max_uses", name: "invitations_uses_within_cap"
  end

  create_table "memberships", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "channel_id", null: false
    t.datetime "created_at", null: false
    t.string "display_name", null: false
    t.datetime "favorited_at"
    t.datetime "joined_at"
    t.integer "role", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.datetime "welcomed_at"
    t.index ["account_id", "channel_id"], name: "index_memberships_on_account_id_and_channel_id", unique: true
    t.index ["account_id", "favorited_at"], name: "index_memberships_on_account_id_and_favorited_at", where: "(favorited_at IS NOT NULL)"
    t.index ["account_id"], name: "index_memberships_on_account_id"
    t.index ["channel_id", "id"], name: "index_memberships_on_channel_id_and_id"
    t.index ["channel_id", "role"], name: "index_memberships_on_channel_id_and_role"
    t.index ["channel_id"], name: "index_memberships_on_channel_id"
  end

  create_table "mentions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.bigint "message_id", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_mentions_on_account_id"
    t.index ["message_id", "account_id"], name: "index_mentions_on_message_id_and_account_id", unique: true
    t.index ["message_id"], name: "index_mentions_on_message_id"
  end

  create_table "messages", force: :cascade do |t|
    t.boolean "action", default: false, null: false
    t.bigint "author_id", null: false
    t.text "body"
    t.virtual "body_tsv", type: :tsvector, as: "to_tsvector('simple'::regconfig, COALESCE(body, ''::text))", stored: true
    t.datetime "created_at", null: false
    t.datetime "deleted_at"
    t.datetime "edited_at"
    t.datetime "last_reply_at"
    t.integer "mention_scope", default: 0, null: false
    t.bigint "messageable_id", null: false
    t.string "messageable_type", null: false
    t.bigint "parent_message_id"
    t.integer "replies_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.integer "voice_note_duration_ms"
    t.integer "voice_note_status"
    t.index ["author_id"], name: "index_messages_on_author_id"
    t.index ["body_tsv"], name: "index_messages_on_body_tsv", where: "(deleted_at IS NULL)", using: :gin
    t.index ["deleted_at"], name: "index_messages_on_deleted_at"
    t.index ["messageable_type", "messageable_id", "created_at", "id"], name: "index_messages_on_messageable_and_cursor"
    t.index ["messageable_type", "messageable_id", "created_at", "id"], name: "index_messages_on_root_messageable_cursor", where: "(parent_message_id IS NULL)"
    t.index ["parent_message_id", "created_at", "id"], name: "index_messages_on_parent_and_cursor"
    t.check_constraint "voice_note_status = ANY (ARRAY[0, 1, 2])", name: "messages_voice_note_status_range"
  end

  create_table "pinned_messages", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "message_id", null: false
    t.bigint "pinned_by_id", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id"], name: "index_pinned_messages_on_message_id", unique: true
    t.index ["pinned_by_id"], name: "index_pinned_messages_on_pinned_by_id"
  end

  create_table "reactions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.string "emoji", null: false
    t.bigint "message_id", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_reactions_on_account_id"
    t.index ["message_id", "account_id", "emoji"], name: "index_reactions_on_message_id_and_account_id_and_emoji", unique: true
    t.index ["message_id"], name: "index_reactions_on_message_id"
  end

  create_table "recovery_codes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "code_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "used_at"
    t.index ["account_id"], name: "index_recovery_codes_on_account_id"
  end

  create_table "room_reads", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "last_read_message_id"
    t.bigint "membership_id", null: false
    t.bigint "room_id", null: false
    t.datetime "updated_at", null: false
    t.index ["membership_id", "room_id"], name: "index_room_reads_on_membership_id_and_room_id", unique: true
    t.index ["room_id"], name: "index_room_reads_on_room_id"
  end

  create_table "rooms", force: :cascade do |t|
    t.bigint "channel_id", null: false
    t.datetime "created_at", null: false
    t.integer "min_role"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.integer "post_policy", default: 0, null: false
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.index ["channel_id", "position"], name: "index_rooms_on_channel_id_and_position"
    t.index ["channel_id", "slug"], name: "index_rooms_on_channel_id_and_slug", unique: true
    t.index ["channel_id"], name: "index_rooms_on_channel_id"
    t.check_constraint "min_role IS NULL OR (min_role = ANY (ARRAY[0, 1, 2]))", name: "rooms_min_role_range"
    t.check_constraint "post_policy = ANY (ARRAY[0, 1, 2])", name: "rooms_post_policy_range"
  end

  create_table "saved_messages", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.bigint "message_id", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at", "id"], name: "index_saved_messages_on_account_id_and_created_at_and_id"
    t.index ["account_id", "message_id"], name: "index_saved_messages_on_account_id_and_message_id", unique: true
    t.index ["account_id"], name: "index_saved_messages_on_account_id"
    t.index ["message_id"], name: "index_saved_messages_on_message_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.index ["account_id"], name: "index_sessions_on_account_id"
  end

  create_table "thread_reads", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "last_read_at", null: false
    t.bigint "root_message_id", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "root_message_id"], name: "index_thread_reads_on_account_id_and_root_message_id", unique: true
    t.index ["account_id"], name: "index_thread_reads_on_account_id"
    t.index ["root_message_id"], name: "index_thread_reads_on_root_message_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "api_tokens", "accounts"
  add_foreign_key "bans", "accounts"
  add_foreign_key "bans", "accounts", column: "banned_by_id"
  add_foreign_key "bans", "channels"
  add_foreign_key "blocks", "accounts", column: "blocked_account_id"
  add_foreign_key "blocks", "accounts", column: "blocker_account_id"
  add_foreign_key "channels", "accounts", column: "owner_id"
  add_foreign_key "conversation_participants", "accounts"
  add_foreign_key "conversation_participants", "conversations"
  add_foreign_key "identities", "accounts"
  add_foreign_key "invitations", "accounts", column: "accepted_by_id"
  add_foreign_key "invitations", "accounts", column: "inviter_id"
  add_foreign_key "invitations", "channels"
  add_foreign_key "memberships", "accounts"
  add_foreign_key "memberships", "channels"
  add_foreign_key "mentions", "accounts"
  add_foreign_key "mentions", "messages"
  add_foreign_key "messages", "accounts", column: "author_id"
  add_foreign_key "messages", "messages", column: "parent_message_id"
  add_foreign_key "pinned_messages", "accounts", column: "pinned_by_id"
  add_foreign_key "pinned_messages", "messages"
  add_foreign_key "reactions", "accounts"
  add_foreign_key "reactions", "messages"
  add_foreign_key "recovery_codes", "accounts"
  add_foreign_key "room_reads", "memberships"
  add_foreign_key "room_reads", "rooms"
  add_foreign_key "rooms", "channels"
  add_foreign_key "saved_messages", "accounts"
  add_foreign_key "saved_messages", "messages"
  add_foreign_key "sessions", "accounts"
  add_foreign_key "thread_reads", "accounts"
  add_foreign_key "thread_reads", "messages", column: "root_message_id"
end
