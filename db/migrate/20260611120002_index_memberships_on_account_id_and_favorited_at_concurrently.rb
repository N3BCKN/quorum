class IndexMembershipsOnAccountIdAndFavoritedAtConcurrently < ActiveRecord::Migration[8.1]
  # Partial index backing "this account's favorited channels"
  # (WHERE account_id = ? AND favorited_at IS NOT NULL). Partial so it stays tiny —
  # it only holds the favorited rows, not every membership. Built CONCURRENTLY so
  # it takes only a SHARE UPDATE EXCLUSIVE lock; concurrent reads/writes keep going.
  #
  # CONCURRENTLY cannot run inside a transaction, so the DDL transaction is
  # disabled and the migration is NOT atomic. A failed concurrent build leaves an
  # INVALID index behind; if_not_exists / if_exists make a re-run safe.
  disable_ddl_transaction!

  def up
    add_index :memberships, [ :account_id, :favorited_at ],
              where: "favorited_at IS NOT NULL",
              name: "index_memberships_on_account_id_and_favorited_at",
              algorithm: :concurrently, if_not_exists: true
  end

  def down
    remove_index :memberships, name: "index_memberships_on_account_id_and_favorited_at",
                 algorithm: :concurrently, if_exists: true
  end
end
