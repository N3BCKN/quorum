class MessageImagesController < ApplicationController
  # Active Storage's own blob/representation URLs are bearer-access — anyone
  # holding the URL can fetch the file, regardless of room membership/rank.
  # Gate image access behind RoomPolicy#show? (the same rule that authorizes
  # reading the room), then redirect to the short-lived storage URL.
  def show
    message = Message.kept.find(params[:message_id])
    room = message.messageable
    raise ActiveRecord::RecordNotFound unless room.is_a?(Room)

    authorize! room, to: :show?

    attachment = ActiveStorage::Attachment.find_by!(id: params[:id], record: message, name: "images")
    target = params[:variant] == "display" ? attachment.variant(:display) : attachment

    redirect_to url_for(target), allow_other_host: true
  end
end
