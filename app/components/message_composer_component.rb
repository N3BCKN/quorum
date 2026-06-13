# The message composer (textarea + image attach + send). Replaced wholesale by
# the create turbo_stream after a send — a fresh instance clears the fields and
# any validation errors. Pass a persisted-but-invalid `message` to surface errors.
#
# `parent_message` (THREADS-1): nil = the main room composer (UNCHANGED — same dom id,
# same URL). When set, this is the THREAD reply composer for that root: it posts to the
# replies path with a hidden parent_message_id and uses a root-namespaced dom id so it
# doesn't collide with the main composer. Same Stimulus controllers either way (they key
# off the form, not the URL).
class MessageComposerComponent < ApplicationComponent
  def initialize(channel:, room:, message: nil, parent_message: nil)
    @channel = channel
    @room = room
    @parent_message = parent_message
    @message = message || Message.new
  end

  def thread?
    @parent_message.present?
  end

  def composer_id
    thread? ? "#{dom_id(@room)}_thread_#{@parent_message.id}_composer" : "#{dom_id(@room)}_composer"
  end

  # Where the form posts: the shared messages path for the main composer, or the nested
  # replies path for a thread reply (carries the root as :message_id).
  def form_url
    if thread?
      helpers.channel_room_message_replies_path(@channel, @room, @parent_message)
    else
      helpers.channel_room_messages_path(@channel, @room)
    end
  end
end
