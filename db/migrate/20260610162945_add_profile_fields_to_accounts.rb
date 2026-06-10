class AddProfileFieldsToAccounts < ActiveRecord::Migration[8.1]
  def change
    add_column :accounts, :bio, :text
    add_column :accounts, :custom_status, :string
    add_column :accounts, :birth_year, :integer
    add_column :accounts, :location, :string
    add_column :accounts, :timezone, :string
    add_column :accounts, :website_url, :string
    add_column :accounts, :github_url, :string
    add_column :accounts, :linkedin_url, :string
  end
end
