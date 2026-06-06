class HomeController < ApplicationController
  skip_verify_authorized # shows the signed-in account's own data, no record to authorize

  def show
  end
end
