# Pre-generates the :display variant for a message's images off the request path
# (CLAUDE.md/scalability: never process variants inline). Idempotent — operates
# on an id and re-running just re-confirms already-processed variants.
class ProcessMessageImagesJob < ApplicationJob
  queue_as :default

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.nil?

    message.images.each do |image|
      next if Message.serve_original?(image.blob.content_type)

      image.variant(:display).processed
    end
  end
end
