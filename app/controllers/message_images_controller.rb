class MessageImagesController < ApplicationController
  # Active Storage's own blob/representation URLs are bearer-access — anyone
  # holding the URL can fetch the file, regardless of room membership/rank.
  # Gate image access behind the messageable's own #show? rule (RoomPolicy for a
  # Room, ConversationPolicy for a DM) — the same rule that authorizes reading the
  # container — then redirect to the short-lived storage URL.
  def show
    message = Message.kept.find(params[:message_id])
    messageable = message.messageable
    raise ActiveRecord::RecordNotFound unless messageable.is_a?(Room) || messageable.is_a?(Conversation)

    authorize! messageable, to: :show?

    attachment = ActiveStorage::Attachment.find_by!(id: params[:id], record: message, name: "images")
    # GIF-y serwujemy zawsze jako oryginał — nie generujemy wariantu na żądanie,
    # nawet gdy URL wymusza ?variant=display (animacja + brak przetwarzania klatek).
    wants_variant = params[:variant] == "display" && !Message.serve_original?(attachment.blob.content_type)
    target = wants_variant ? attachment.variant(:display) : attachment

    redirect_to url_for(target), allow_other_host: true
  end
end
