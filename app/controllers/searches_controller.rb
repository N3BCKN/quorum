# Full-text message search surface. The query is run by MessageSearch, scoped to
# what the account may read by Message.searchable_by — that scope IS the
# authorization boundary here (no per-record subject to authorize!), so we opt out
# of ActionPolicy's verify_authorized. The boundary is unit-tested in
# spec/services/message_search_spec.rb.
class SearchesController < ApplicationController
  layout "shell"

  before_action :load_shell

  # Authorization is the searchable_by scope, not a policy on a record.
  skip_verify_authorized

  # Live-as-you-type fires one query per (debounced) keystroke, each a tsvector @@
  # plus ts_headline scan — cap it so a scripted client can't hammer the DB. Keyed
  # by account (shared egress IPs); mirrors MentionablesController/ReactionsController.
  rate_limit to: 60, within: 1.minute,
             by: -> { current_account&.id },
             with: -> { head :too_many_requests },
             store: Rails.application.config.x.rate_limit_store

  def show
    @scope_record = resolve_scope
    @result = MessageSearch.new(
      account: current_account,
      query: params[:q],
      scope: @scope_record,
      before_time: params[:before_time],
      before_id: params[:before_id]
    ).call

    respond_to do |format|
      format.html                 # full page (direct GET) + live frame navigation
      format.turbo_stream         # keyset "load more" (append + refresh cursor)
    end
  end

  private

  # "This room / this conversation" narrowing. Resolved through Action Policy
  # relation scopes so an account can't get a scope label (channel/room/DM name)
  # for a space it can't read — and MessageSearch double-gates results by
  # searchable_by regardless. Unknown/foreign id -> nil -> global search.
  def resolve_scope
    case params[:scope]
    when "room"
      room = Room.find_by(id: params[:room_id])
      room && authorized_scope(room.channel.rooms, scope_options: { channel: room.channel })
                .find_by(id: room.id)
    when "conversation"
      authorized_scope(Conversation.where(id: params[:conversation_id])).first
    end
  end

  # Channel rail chrome (same shape as ConversationsController#load_shell, minus the
  # DM sidebar). Read-only; touches no nav/shell file.
  def load_shell
    @channels = authorized_scope(Channel.all).order(:name)
    conversations = authorized_scope(Conversation.all).to_a
    @unread = NavUnread.build(account: current_account, channels: @channels, conversations: conversations)
  end
end
