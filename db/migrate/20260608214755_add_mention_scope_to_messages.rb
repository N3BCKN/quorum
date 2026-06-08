class AddMentionScopeToMessages < ActiveRecord::Migration[8.1]
  def change
    # Collective-mention flag (none|room|channel). Read only on a message row that
    # is already loaded — never queried or sorted on a hot path — so no index.
    add_column :messages, :mention_scope, :integer, default: 0, null: false
  end
end
