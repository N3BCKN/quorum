class AddFavoritedAtToMemberships < ActiveRecord::Migration[8.1]
  # Per-user "favorite" flag on the join model: a Membership is already
  # per-(account, channel), so favoriting belongs here — no separate table needed.
  # NULL = not favorited; a timestamp = favorited (and when). The partial index
  # that backs the "this account's favorites" query is added CONCURRENTLY in the
  # next migration.
  def change
    add_column :memberships, :favorited_at, :datetime
  end
end
