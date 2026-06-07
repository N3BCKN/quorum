class Settings::BaseController < ApplicationController
  layout "settings"
  before_action :set_account

  private

  def set_account
    @account = current_account
  end
end
