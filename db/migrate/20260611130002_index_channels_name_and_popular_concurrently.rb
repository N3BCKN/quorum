class IndexChannelsNameAndPopularConcurrently < ActiveRecord::Migration[8.1]
  # Two indexes for the public workspace catalogue, both PARTIAL on the exact
  # predicate the catalogue always uses (public + active) so they stay small and
  # cover every catalogue hit. Built CONCURRENTLY so they never hold a blocking
  # lock; a failed concurrent build leaves an INVALID index, so if_not_exists /
  # if_exists make a re-run safe (mirrors index_messages_body_tsv_concurrently).
  disable_ddl_transaction!

  def up
    # Substring / prefix search: ILIKE '%term%' on name, served by GIN trigram.
    add_index :channels, :name, using: :gin, opclass: :gin_trgm_ops,
              where: "visibility = 0 AND archived_at IS NULL",
              name: "index_channels_on_name_trgm",
              algorithm: :concurrently, if_not_exists: true

    # "Popular channels": ORDER BY memberships_count DESC LIMIT N over public+active.
    add_index :channels, :memberships_count, order: { memberships_count: :desc },
              where: "visibility = 0 AND archived_at IS NULL",
              name: "index_channels_on_popular",
              algorithm: :concurrently, if_not_exists: true
  end

  def down
    remove_index :channels, name: "index_channels_on_name_trgm",
                 algorithm: :concurrently, if_exists: true
    remove_index :channels, name: "index_channels_on_popular",
                 algorithm: :concurrently, if_exists: true
  end
end
