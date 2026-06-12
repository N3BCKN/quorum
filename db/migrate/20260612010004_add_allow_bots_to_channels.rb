class AddAllowBotsToChannels < ActiveRecord::Migration[8.1]
  def change
    # Per-channel toggle: when false, bot accounts can't post in this channel's rooms
    # ("this channel is for humans only"). Default true — bots are allowed unless an
    # admin/owner opts out. No index — never filtered/sorted on.
    add_column :channels, :allow_bots, :boolean, default: true, null: false
  end
end
