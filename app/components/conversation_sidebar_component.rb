# The 300px DM sidebar: search + the account's conversation list. Mirrors the
# room sidebar's role but for direct messages. `last_messages` (conversation_id →
# Message) and eager-loaded participants are supplied by the controller so every
# row renders without a query (no N+1).
class ConversationSidebarComponent < ApplicationComponent
  def initialize(conversations:, last_messages:, current_account:, current_conversation: nil, unread: nil)
    @conversations = conversations
    @last_messages = last_messages
    @current_account = current_account
    @current_conversation = current_conversation
    @unread = unread || NavUnread.empty
  end

  def unread_for(conversation) = @unread.conversation(conversation.id)

  def title_for(conversation)
    conversation.title_for(@current_account)
  end

  # The other participant of a 1:1 (nil for a group) — drives the row avatar.
  # Participants are eager-loaded by the controller, so this is query-free.
  def avatar_account(conversation)
    conversation.other_account(than: @current_account)
  end

  def active?(conversation)
    conversation.id == @current_conversation&.id
  end

  def last_message(conversation)
    @last_messages[conversation.id]
  end

  def preview(conversation)
    message = last_message(conversation)
    return "No messages yet" if message.nil?

    message.body.presence || "Sent an attachment"
  end

  def timestamp(conversation)
    time = last_message(conversation)&.created_at || conversation.created_at
    short_time(time)
  end

  # Presence dot from the other account's USER-SET status (technical/live presence
  # is a realtime concern, DM-2). Group conversations show no dot.
  def status_dot_class(conversation)
    other = conversation.other_account(than: @current_account)
    helpers.dm_status_color(other&.status)
  end

  private

  def short_time(time)
    return "" if time.nil?

    if time.to_date == Date.current
      time.strftime("%H:%M")
    elsif time.to_date == Date.yesterday
      "Yest"
    elsif time > 6.days.ago
      time.strftime("%a")
    else
      time.strftime("%-d %b")
    end
  end
end
