# @-autocomplete suggestions for a conversation's composer. Sibling of
# MentionablesController for the DM context: authorize! @conversation#show? gates it
# to participants, and MentionableMembers only returns the other participants — so
# it can never reveal accounts outside the conversation.
class ConversationMentionablesController < ApplicationController
  before_action :set_conversation

  # Per-keystroke ILIKE scan — cap it so a scripted client can't hammer the
  # endpoint (DB load / handle harvesting). Keyed by account; mirrors
  # MentionablesController and ReactionsController.
  rate_limit to: 60, within: 1.minute,
             by: -> { current_account&.id },
             with: -> { head :too_many_requests },
             store: Rails.application.config.x.rate_limit_store

  def index
    authorize! @conversation, to: :show?

    suggestions = MentionableMembers.for(
      messageable: @conversation, query: params[:q], except: current_account
    )

    render MentionSuggestionComponent.with_collection(suggestions), layout: false
  end

  private

  def set_conversation
    @conversation = Conversation.find(params[:conversation_id])
  end
end
