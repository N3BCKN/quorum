# The current account's PRIVATE "Saved messages" view — its own bookmarks across
# every channel and DM. Access control is the data itself (the account's own saves,
# re-filtered by Message.searchable_by in the service), not a per-record policy, so
# we opt out of the authorize! check but still never surface anything outside the
# read boundary.
class SavedMessagesController < ApplicationController
  skip_verify_authorized

  def show
    @result = SavedMessagesList.new(viewer: current_account).call
  end
end
