class CreateAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :accounts do |t|
      t.string :account_name, null: false
      t.string :email, null: false
      t.string :password_digest # nullable: OAuth-only accounts have no password
      t.integer :status, null: false, default: 3 # enum: online:0 away:1 dnd:2 offline:3

      t.timestamps
    end

    add_index :accounts, :account_name, unique: true
    add_index :accounts, :email, unique: true
  end
end
