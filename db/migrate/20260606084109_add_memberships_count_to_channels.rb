class AddMembershipsCountToChannels < ActiveRecord::Migration[8.1]
  def up
    add_column :channels, :memberships_count, :integer, null: false, default: 0
    # Composite index supports keyset pagination of a channel's member list
    # (WHERE channel_id = ? AND id > ? ORDER BY id).
    add_index :memberships, [ :channel_id, :id ]

    # Backfill the counter for any existing channels.
    execute <<~SQL.squish
      UPDATE channels
      SET memberships_count = (
        SELECT COUNT(*) FROM memberships WHERE memberships.channel_id = channels.id
      )
    SQL
  end

  def down
    remove_index :memberships, [ :channel_id, :id ]
    remove_column :channels, :memberships_count
  end
end
