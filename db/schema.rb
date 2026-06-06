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

ActiveRecord::Schema[8.1].define(version: 2026_06_06_221024) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "accounts", force: :cascade do |t|
    t.string "account_name"
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.string "password_digest"
    t.integer "status", default: 3, null: false
    t.datetime "updated_at", null: false
    t.index ["account_name"], name: "index_accounts_on_account_name", unique: true
    t.index ["email"], name: "index_accounts_on_email", unique: true
  end

  create_table "channels", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "memberships_count", default: 0, null: false
    t.string "name", null: false
    t.bigint "owner_id", null: false
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.integer "visibility", default: 0, null: false
    t.index ["owner_id"], name: "index_channels_on_owner_id"
    t.index ["slug"], name: "index_channels_on_slug", unique: true
    t.index ["visibility"], name: "index_channels_on_visibility"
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

  create_table "memberships", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "channel_id", null: false
    t.datetime "created_at", null: false
    t.string "display_name", null: false
    t.datetime "joined_at"
    t.integer "role", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "channel_id"], name: "index_memberships_on_account_id_and_channel_id", unique: true
    t.index ["account_id"], name: "index_memberships_on_account_id"
    t.index ["channel_id", "id"], name: "index_memberships_on_channel_id_and_id"
    t.index ["channel_id", "role"], name: "index_memberships_on_channel_id_and_role"
    t.index ["channel_id"], name: "index_memberships_on_channel_id"
  end

  create_table "rooms", force: :cascade do |t|
    t.bigint "channel_id", null: false
    t.datetime "created_at", null: false
    t.integer "min_role"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.index ["channel_id", "position"], name: "index_rooms_on_channel_id_and_position"
    t.index ["channel_id", "slug"], name: "index_rooms_on_channel_id_and_slug", unique: true
    t.index ["channel_id"], name: "index_rooms_on_channel_id"
    t.check_constraint "min_role IS NULL OR (min_role = ANY (ARRAY[0, 1, 2]))", name: "rooms_min_role_range"
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.index ["account_id"], name: "index_sessions_on_account_id"
  end

  add_foreign_key "channels", "accounts", column: "owner_id"
  add_foreign_key "identities", "accounts"
  add_foreign_key "memberships", "accounts"
  add_foreign_key "memberships", "channels"
  add_foreign_key "rooms", "channels"
  add_foreign_key "sessions", "accounts"
end
