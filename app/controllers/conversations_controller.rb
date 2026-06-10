class ConversationsController < ApplicationController
  layout "shell"

  before_action :load_shell, only: [ :index, :show ]

  # index authorizes via scope (relation_scope on ConversationPolicy), not
  # authorize! — opt out of the per-record check but require the scope was applied.
  # create is gated below by AccountPolicy#direct_message? on the target account
  # (you may only DM someone you share an active channel with) — a policy check,
  # not authorize! on a not-yet-existing Conversation record.
  skip_verify_authorized only: [ :index, :create ]
  verify_authorized_scoped only: :index

  def index
  end

  def show
    @conversation = Conversation.find(params[:id])
    authorize! @conversation, to: :show?

    # `message_id` (search-result deep link) loads the window ending at that message
    # so the view lands on it; absent → newest window as before.
    @page = ConversationMessagePage.new(conversation: @conversation, viewer: current_account, around_id: params[:message_id]).call
    # Pinned count for the header badge (kept-only, matches the Pinned panel). One COUNT.
    @pinned_count = @conversation.messages.joins(:pin).where(messages: { deleted_at: nil }).count
    # Entering the conversation marks it read (idempotent, background).
    MarkReadJob.perform_later(current_account.id, "Conversation", @conversation.id)
  end

  # Start (or reopen) a 1:1 with another account — dedup is the service's job.
  # The UI entry points (profile / member list) are wired in DM-3.
  def create
    # find_by (not find!): a bad id falls through to the service's nil-guard and
    # the friendly error, rather than raising RecordNotFound.
    other = Account.find_by(id: params[:other_account_id])

    # Authorization (policy, never inline): you may only open a DM with someone you
    # share an active channel with. A nil id skips the check and falls through to
    # the service's "Invalid conversation participant." error below.
    if other && !allowed_to?(:direct_message?, other)
      return redirect_to conversations_path,
        alert: "You can only message people you share a channel with."
    end

    service = FindOrCreateDirectConversation.new(account: current_account, other: other)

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
                       .includes(conversation_participants: { account: { avatar_attachment: :blob } }).to_a
    @last_messages = last_messages_for(@conversations)
    # Most-recently-active first (last message, else creation).
    @conversations.sort_by! { |c| -((@last_messages[c.id]&.created_at || c.created_at).to_i) }
    # Nav unread badges (rail per-channel + DM sidebar per-conversation + DM icon).
    @unread = NavUnread.build(account: current_account, channels: @channels, conversations: @conversations)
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
