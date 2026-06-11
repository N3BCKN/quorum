class CreateBans < ActiveRecord::Migration[8.1]
  def change
    create_table :bans do |t|
      t.references :channel, null: false, foreign_key: true, index: false
      t.references :account, null: false, foreign_key: true, index: false
      # The admin who issued the ban (audit trail). Nullable so the row survives
      # if that account is later removed.
      t.bigint :banned_by_id
      t.text :reason # nullable: a reason is optional

      t.timestamps
    end

    add_index :bans, [ :channel_id, :account_id ]
    # NOT VALID: skips the full-table scan under ShareRowExclusiveLock at add time;
    # validated separately in ValidateDeferredConstraints.
    add_foreign_key :bans, :accounts, column: :banned_by_id, validate: false
  end
end
