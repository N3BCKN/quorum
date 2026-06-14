# One search hit: a breadcrumb context (channel › room, or the DM title), the
# author and timestamp, the highlighted snippet, and a deep link to the message.
# Pure render — author name and context are resolved once by MessageSearch and
# passed in (no DB calls here, no N+1 across the result set).
class SearchResultComponent < ApplicationComponent
  def initialize(message:, author_name:, context:)
    @message = message
    @author_name = author_name
    @context = context
  end

  def author_name
    @author_name.presence || "Unknown"
  end

  def context_label
    @context&.label
  end

  def timestamp
    @message.created_at.strftime("%b %-d, %Y · %l:%M %p").squeeze(" ")
  end

  # A thread REPLY hit (THREADS-3): the reply lives in the thread panel, NOT the main
  # timeline (RoomMessagePage filters parent_message_id IS NULL), so a `message_id` deep
  # link would land on an absent anchor. Route it to open the thread panel for its root and
  # scroll to the reply instead. Roots and ordinary messages keep the timeline deep link.
  def reply?
    @context&.target.is_a?(Room) && @message.parent_message_id.present?
  end

  # Deep link to the message: the room/conversation it lives in, with `message_id`
  # so the page loads the window ENDING at this message (RoomMessagePage/
  # ConversationMessagePage `around_id`) and the timeline scrolls to + flashes it —
  # wherever it sits in history, not just within the newest-50 window. A reply instead
  # opens the room with the thread panel pre-opened on its root, anchored to the reply.
  def message_path
    target = @context&.target
    case target
    when Room
      if reply?
        helpers.channel_room_path(target.channel, target,
                                  open_thread_id: @message.parent_message_id, anchor_reply_id: @message.id)
      else
        helpers.channel_room_path(target.channel, target, message_id: @message.id)
      end
    when Conversation
      helpers.conversation_path(target, message_id: @message.id)
    end
  end

  # XSS-safe highlight: ts_headline does NOT escape the body, so we escape the whole
  # snippet first, THEN swap the control-char sentinels for <mark>. The only literal
  # HTML that survives is the <mark> we inject — no attacker-controlled byte can
  # produce a tag.
  def highlighted_snippet
    ERB::Util.html_escape(@message.search_snippet.to_s)
             .gsub(MessageSearch::START_SEL, '<mark class="bg-accent-tint text-text rounded px-0.5">')
             .gsub(MessageSearch::STOP_SEL, "</mark>")
             .html_safe
  end
end
