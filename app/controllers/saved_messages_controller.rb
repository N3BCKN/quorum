# The current account's PRIVATE "Saved messages" view — its own bookmarks across
# every channel and DM. Access control is the data itself (the account's own saves,
# re-filtered by Message.searchable_by in the service), not a per-record policy, so
# we opt out of the authorize! check but still never surface anything outside the
# read boundary.
class SavedMessagesController < ApplicationController
  layout "shell"

  before_action :load_shell

  skip_verify_authorized

  def show
    @result = SavedMessagesList.new(viewer: current_account).call
  end

  private

  # Channel rail chrome for the global page (rail only, no sidebar) — same shape as
  # SearchesController#load_shell.
  def load_shell
    @channels = authorized_scope(Channel.all).order(:name)
    conversations = authorized_scope(Conversation.all).to_a
    @unread = NavUnread.build(account: current_account, channels: @channels, conversations: conversations)
  end
end
