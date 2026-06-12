class AddBotToAccounts < ActiveRecord::Migration[8.1]
  def change
    # Marks an Account as an automation (a "bot"). Self-declared label, drives the
    # BOT badge and the per-channel allow_bots gate. No index — bots are rare and we
    # never filter on it on a hot path (mirrors the welcome_message precedent).
    add_column :accounts, :bot, :boolean, default: false, null: false
  end
end
