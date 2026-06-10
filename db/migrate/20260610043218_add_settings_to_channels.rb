class AddSettingsToChannels < ActiveRecord::Migration[8.1]
  def change
    add_column :channels, :description, :text
    add_column :channels, :archived_at, :datetime
    add_index :channels, :archived_at
  end
end
