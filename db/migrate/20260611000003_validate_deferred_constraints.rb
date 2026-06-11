class ValidateDeferredConstraints < ActiveRecord::Migration[8.1]
  # Validates the check constraints and FK that were added NOT VALID in earlier
  # migrations. VALIDATE takes only a SHARE UPDATE EXCLUSIVE lock, so concurrent
  # reads and writes are not blocked while existing rows are scanned.
  #
  # On a very large table, each validation should be its own deploy so the lock is
  # released between them; bundled here because these tables are small today.
  def up
    validate_check_constraint :messages, name: "messages_voice_note_status_range"
    validate_check_constraint :rooms, name: "rooms_post_policy_range"
    validate_check_constraint :rooms, name: "rooms_min_role_range"
    validate_check_constraint :invitations, name: "invitations_email_single_use"
    validate_foreign_key :bans, column: :banned_by_id
  end

  # Constraints live in their original migrations; nothing to undo here.
  def down; end
end
