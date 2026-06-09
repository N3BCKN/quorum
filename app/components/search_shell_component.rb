# The search app shell: graphite channel rail (off-canvas drawer on mobile) + a
# slot for the search main column. Parallel to ConversationShellComponent but
# without a left sidebar — search is a full-width surface. Reuses ChannelRailComponent
# and the shared drawer controller; does not rebuild or edit the nav/shell.
class SearchShellComponent < ApplicationComponent
  def initialize(channels:, current_account:, unread: nil)
    @channels = channels
    @current_account = current_account
    @unread = unread || NavUnread.empty
  end
end
