class AddEmailConfirmedAtToAccounts < ActiveRecord::Migration[8.1]
  def up
    add_column :accounts, :email_confirmed_at, :datetime
    # Grandfather every pre-existing account as confirmed: email confirmation is
    # opt-in going forward, so accounts created before this feature must not be
    # suddenly locked behind a confirmation they never had a chance to perform.
    up_only { execute "UPDATE accounts SET email_confirmed_at = NOW() WHERE email_confirmed_at IS NULL" }
  end

  def down
    remove_column :accounts, :email_confirmed_at
  end
end
