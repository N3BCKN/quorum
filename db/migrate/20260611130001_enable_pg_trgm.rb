class EnablePgTrgm < ActiveRecord::Migration[8.1]
  # Enable pg_trgm so a GIN trigram index can back substring (ILIKE '%term%')
  # search on channel names. Kept SEPARATE from the concurrent-index migration:
  # CREATE EXTENSION must run inside the default DDL transaction, while the index
  # build runs with disable_ddl_transaction!.
  def up
    enable_extension "pg_trgm" unless extension_enabled?("pg_trgm")
  end

  def down
    # Leave the extension in place — removing it would drop any dependent index.
  end
end
