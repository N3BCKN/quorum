class AddActionToMessages < ActiveRecord::Migration[8.1]
  # Marks a message produced by the /me command, so the message components render it
  # as an action ("* alice waves") instead of a standard row. Set server-side only
  # (never mass-assigned). NOT NULL with a false default so every existing/standard
  # message is unambiguously non-action.
  def change
    add_column :messages, :action, :boolean, null: false, default: false
  end
end
