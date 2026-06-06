class MakeAccountNameNullable < ActiveRecord::Migration[8.1]
  def change
    # account_name is set after sign-up (later onboarding step), not at registration.
    # The unique index stays; Postgres allows multiple NULLs under a unique index.
    change_column_null :accounts, :account_name, true
  end
end
