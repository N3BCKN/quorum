class MessageVoiceNotesController < ApplicationController
  # Same access discipline as message images: Active Storage's own blob URLs are
  # bearer-access (anyone holding the URL fetches the file). Gate the voice note
  # behind the messageable's own #show? rule (RoomPolicy for a Room,
  # ConversationPolicy for a DM) — the rule that authorizes reading the container —
  # then redirect to the short-lived storage URL. No variant: audio is already
  # normalized to MP3 by TranscodeVoiceNoteJob.
  def show
    message = Message.kept.find(params[:message_id])
    messageable = message.messageable
    raise ActiveRecord::RecordNotFound unless messageable.is_a?(Room) || messageable.is_a?(Conversation)

    authorize! messageable, to: :show?
    raise ActiveRecord::RecordNotFound unless message.voice_note.attached?

    redirect_to url_for(message.voice_note), allow_other_host: true
  end
end
