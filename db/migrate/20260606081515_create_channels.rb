class CreateChannels < ActiveRecord::Migration[8.1]
  def change
    create_table :channels do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.integer :visibility, null: false, default: 0 # enum: public:0 private:1
      t.references :owner, null: false, foreign_key: { to_table: :accounts }, index: true

      t.timestamps

      t.index :slug, unique: true
      t.index :visibility # public-channel search
    end
  end
end
