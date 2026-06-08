class CreateConversationParticipants < ActiveRecord::Migration[8.1]
  def change
    create_table :conversation_participants do |t|
      # The (conversation_id, account_id) unique index below is left-prefixed on
      # conversation_id, so the per-reference conversation index would be
      # redundant — skip it. Keep account_id indexed: "list this account's
      # conversations" leads with account_id.
      t.references :conversation, null: false, foreign_key: true, index: false
      t.references :account, null: false, foreign_key: true, index: true
      # Read-state cursor (drives unread counts in a later slice); unused in DM-1.
      t.bigint :last_read_message_id

      t.timestamps
    end

    add_index :conversation_participants, [ :conversation_id, :account_id ], unique: true
  end
end
