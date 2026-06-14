class NotificationMailer < ApplicationMailer
  # Both methods receive the recipient + the triggering message via `.with`. They
  # only ever expose what the recipient is already authorized to read: the author's
  # name, where it happened, and a SHORT preview of that one message — never channel
  # history or attachments. NotifyOfflineRecipientsJob has already confirmed the
  # recipient is an authorized recipient, is offline, and isn't throttled.
  PREVIEW_LIMIT = 140

  def mention_email
    @recipient = params[:recipient]
    @message = params[:message]
    @room = @message.messageable
    @channel = @room.channel
    @author_name = author_display_name(@channel, @message.author)
    @preview = preview_of(@message)
    @url = channel_room_url(@channel, @room)

    mail(to: @recipient.email, subject: "#{@author_name} mentioned you in ##{@room.name}")
  end

  # THREADS-3: a reply landed in a thread this recipient started. @message is the reply;
  # the URL deep-links into the room with the thread panel pre-opened on the root and
  # scrolled to this reply (same params RoomsController#show consumes).
  def thread_reply_email
    @recipient = params[:recipient]
    @message = params[:message]
    @root = @message.parent_message
    @room = @message.messageable
    @channel = @room.channel
    @author_name = author_display_name(@channel, @message.author)
    @preview = preview_of(@message)
    @url = channel_room_url(@channel, @room, open_thread_id: @root.id, anchor_reply_id: @message.id)

    mail(to: @recipient.email, subject: "#{@author_name} replied to your thread in ##{@room.name}")
  end

  def direct_message_email
    @recipient = params[:recipient]
    @message = params[:message]
    @conversation = @message.messageable
    # DMs are outside any Channel, so there is no per-channel display name here.
    @author_name = @message.author.account_name
    @preview = preview_of(@message)
    @url = conversation_url(@conversation)

    mail(to: @recipient.email, subject: "New message from #{@author_name}")
  end

  private

  # The author's PER-CHANNEL identity (Membership#display_name), never the global
  # Account#account_name — see CLAUDE.md's naming rule. Falls back to the handle if
  # the membership somehow can't be found.
  def author_display_name(channel, author)
    channel.memberships.find_by(account_id: author.id)&.display_name || author.account_name
  end

  # Plain-text preview of the single triggering message; nil for an attachment-only
  # message (nothing safe/useful to quote).
  def preview_of(message)
    body = message.body.to_s.strip
    body.present? ? body.truncate(PREVIEW_LIMIT) : nil
  end
end
