# The DM composer (textarea + image attach + send). Replaced wholesale by the
# create turbo_stream after a send — a fresh instance clears the fields and any
# validation errors. Pass a persisted-but-invalid `message` to surface errors.
# Separate from MessageComposerComponent (which is channel/room-coupled): this one
# posts to the conversation, reusing the shared `composer` Stimulus controller.
class ConversationComposerComponent < ApplicationComponent
  def initialize(conversation:, placeholder:, message: nil)
    @conversation = conversation
    @placeholder = placeholder
    @message = message || Message.new
  end

  def composer_id
    "#{dom_id(@conversation)}_composer"
  end
end
