class AddMembershipsCountToChannels < ActiveRecord::Migration[8.1]
  def up
    add_column :channels, :memberships_count, :integer, null: false, default: 0

    # Backfill the counter for any existing channels.
    execute <<~SQL.squish
      UPDATE channels
      SET memberships_count = (
        SELECT COUNT(*) FROM memberships WHERE memberships.channel_id = channels.id
      )
    SQL
  end

  # The keyset-pagination index on memberships (channel_id, id) is built
  # CONCURRENTLY in a dedicated migration so it never locks the hot table.
  def down
    remove_column :channels, :memberships_count
  end
end
