class CreateInvitations < ActiveRecord::Migration[8.1]
  def change
    create_table :invitations do |t|
      t.references :channel, null: false, foreign_key: true, index: true
      # inviter / accepted_by both reference accounts via custom columns.
      t.references :inviter, null: false, foreign_key: { to_table: :accounts }, index: true
      t.references :accepted_by, foreign_key: { to_table: :accounts } # nullable: only set for single-use email invites

      # Lookup is ALWAYS by digest. Raw token is never stored for email invites;
      # link invites also keep the raw token so the panel can re-display/copy it.
      t.string :token_digest, null: false
      t.string :shareable_token # link invites only (nullable for email invites)

      t.string :email # null => link invite (multi-use); present => email invite (single-use, scoped)
      t.datetime :expires_at, null: false
      t.integer :max_uses, null: false, default: 1
      t.integer :uses_count, null: false, default: 0
      t.datetime :accepted_at # only meaningful for single-use email invites

      t.timestamps

      t.index :token_digest, unique: true
    end

    # Defense-in-depth: a use can never exceed the cap.
    add_check_constraint :invitations, "uses_count <= max_uses", name: "invitations_uses_within_cap"
    add_check_constraint :invitations, "max_uses >= 1", name: "invitations_max_uses_positive"
  end
end
