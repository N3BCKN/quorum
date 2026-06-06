class CreateRooms < ActiveRecord::Migration[8.1]
  def change
    create_table :rooms do |t|
      t.references :channel, null: false, foreign_key: true, index: true
      t.string  :name, null: false
      t.string  :slug, null: false
      t.integer :min_role # nullable: null = open to every active member
      t.integer :position, null: false, default: 0

      t.timestamps
    end

    add_index :rooms, [ :channel_id, :slug ], unique: true
    add_index :rooms, [ :channel_id, :position ]
  end
end
