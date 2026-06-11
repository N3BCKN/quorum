class IndexMembershipsChannelIdAndIdConcurrently < ActiveRecord::Migration[8.1]
  # Composite index supports keyset pagination of a channel's member list
  # (WHERE channel_id = ? AND id > ? ORDER BY id). Built CONCURRENTLY so it
  # takes only a SHARE UPDATE EXCLUSIVE lock — concurrent reads/writes keep going.
  #
  # CONCURRENTLY cannot run inside a transaction, so the DDL transaction is
  # disabled and the migration is NOT atomic. A failed concurrent build leaves an
  # INVALID index behind; if_not_exists / if_exists make a re-run safe.
  disable_ddl_transaction!

  def up
    add_index :memberships, [ :channel_id, :id ],
              algorithm: :concurrently, if_not_exists: true
  end

  def down
    remove_index :memberships, [ :channel_id, :id ],
                 algorithm: :concurrently, if_exists: true
  end
end
