class AddWelcomeMessageToChannels < ActiveRecord::Migration[8.1]
  def change
    # Optional channel welcome message (NULL = disabled). Raw Markdown, rendered
    # through the existing MessageFormatter pipeline. No index — never filtered/sorted on.
    add_column :channels, :welcome_message, :text
  end
end
