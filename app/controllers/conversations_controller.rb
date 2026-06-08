class ConversationsController < ApplicationController
  layout "shell"

  before_action :load_shell, only: [ :index, :show ]

  # index authorizes via scope (relation_scope on ConversationPolicy), not
  # authorize! — opt out of the per-record check but require the scope was applied.
  # create needs no record authorization: it is gated by authentication and the
  # service always makes current_account a participant of (and only ever finds)
  # a conversation it belongs to — so no other account's conversation is reachable.
  skip_verify_authorized only: [ :index, :create ]
  verify_authorized_scoped only: :index

  def index
  end

  def show
    @conversation = Conversation.find(params[:id])
    authorize! @conversation, to: :show?

    @page = ConversationMessagePage.new(conversation: @conversation).call
  end

  # Start (or reopen) a 1:1 with another account — dedup is the service's job.
  # The UI entry points (profile / member list) are wired in DM-3.
  def create
    # find_by (not find!): a bad id falls through to the service's nil-guard and
    # the friendly error, rather than raising RecordNotFound.
    service = FindOrCreateDirectConversation.new(
      account: current_account,
      other: Account.find_by(id: params[:other_account_id])
    )

    if service.call
      redirect_to service.conversation
    else
      redirect_to conversations_path, alert: service.error
    end
  end

  private

  # Conversation list (shared by index + show) for the DM sidebar, plus the
  # channels rail. All scoped/eager-loaded to avoid N+1 (see last_messages_for).
  def load_shell
    @channels = authorized_scope(Channel.all).order(:name)
    @conversations = authorized_scope(Conversation.all)
                       .includes(conversation_participants: :account).to_a
    @last_messages = last_messages_for(@conversations)
    # Most-recently-active first (last message, else creation).
    @conversations.sort_by! { |c| -((@last_messages[c.id]&.created_at || c.created_at).to_i) }
  end

  # One grouped query for the latest message id per conversation (rides the
  # messages composite index), then one load — never per-row `messages.last`.
  def last_messages_for(conversations)
    ids = conversations.map(&:id)
    return {} if ids.empty?

    last_ids = Message.where(messageable_type: "Conversation", messageable_id: ids)
                      .group(:messageable_id).maximum(:id)
    Message.where(id: last_ids.values).includes(:author).index_by(&:messageable_id)
  end
end
