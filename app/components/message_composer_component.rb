# The message composer (textarea + image attach + send). Replaced wholesale by
# the create turbo_stream after a send — a fresh instance clears the fields and
# any validation errors. Pass a persisted-but-invalid `message` to surface errors.
class MessageComposerComponent < ApplicationComponent
  def initialize(channel:, room:, message: nil)
    @channel = channel
    @room = room
    @message = message || Message.new
  end

  def composer_id
    "#{dom_id(@room)}_composer"
  end
end
