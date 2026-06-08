# The DM app shell: graphite channel rail + DM sidebar (off-canvas drawer on
# mobile) and a slot for the main column. Parallel to AppShellComponent but for
# direct messages — reuses ChannelRailComponent and the shared drawer controller;
# swaps the room sidebar for the conversation sidebar. Does not rebuild the shell.
class ConversationShellComponent < ApplicationComponent
  def initialize(channels:, current_account:, conversations:, last_messages:, current_conversation: nil, unread: nil)
    @channels = channels
    @current_account = current_account
    @conversations = conversations
    @last_messages = last_messages
    @current_conversation = current_conversation
    @unread = unread || NavUnread.empty
  end
end
