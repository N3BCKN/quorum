class CreateReactions < ActiveRecord::Migration[8.1]
  def change
    create_table :reactions do |t|
      t.references :message, null: false, foreign_key: true
      t.references :account, null: false, foreign_key: true
      t.string :emoji, null: false

      t.timestamps
    end

    # One emoji per account per message (toggle uniqueness). The message_id index
    # from t.references covers "all reactions for a message"; this composite
    # enforces the no-duplicate rule.
    add_index :reactions, %i[message_id account_id emoji], unique: true
  end
end
