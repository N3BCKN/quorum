class CreateMemberships < ActiveRecord::Migration[8.1]
  def change
    create_table :memberships do |t|
      t.references :account, null: false, foreign_key: true, index: true
      t.references :channel, null: false, foreign_key: true, index: true
      t.string :display_name, null: false # per-channel identity (NOT account_name)
      t.integer :role, null: false, default: 0 # enum: member:0 moderator:1 admin:2
      t.integer :status, null: false, default: 0 # enum: active:0 banned:1
      t.datetime :joined_at

      t.timestamps

      t.index [ :account_id, :channel_id ], unique: true
      t.index [ :channel_id, :role ] # member lists by rank
    end
  end
end
