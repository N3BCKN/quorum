class AddWelcomedAtToMemberships < ActiveRecord::Migration[8.1]
  def change
    # When this member dismissed the channel welcome (NULL = not yet welcomed).
    # No index — always reached via the unique (account_id, channel_id) lookup;
    # the admin reset filters on the already-indexed channel_id.
    add_column :memberships, :welcomed_at, :datetime
  end
end
