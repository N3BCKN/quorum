class ConversationMessagesController < ApplicationController
  layout "shell"

  before_action :set_conversation

  # Anti-spam-flood: cap DM creation per account (mirrors MessagesController — a
  # generous typing burst, `head :too_many_requests` consistent with reactions et al).
  rate_limit to: 30, within: 1.minute,
             by: -> { current_account&.id },
             with: -> { head :too_many_requests },
             store: Rails.application.config.x.rate_limit_store,
             only: :create

  # Older-history page (keyset cursor) — Turbo Stream splices the batch above the
  # current top and refreshes the cursor sentinel. Mirrors MessagesController#index.
  def index
    authorize! @conversation, to: :show?
    @page = ConversationMessagePage.new(
      conversation: @conversation,
      viewer: current_account,
      before_time: params[:before_time],
      before_id: params[:before_id]
    ).call

    respond_to(&:turbo_stream)
  end

  def create
    # Built-in slash commands, intercepted at the front of the pipeline (same shared
    # dispatcher as rooms/API). Action commands (/away etc.) work in a DM too — they
    # change only the sender's own presence and create no message; /shrug and /me
    # produce a normal DM message via the path below.
    result = SlashCommandDispatcher.call(body: message_params[:body], account: current_account)
    case result.kind
    when :handled, :error
      return render_command_result(result)
    when :content
      @message = @conversation.messages.new(message_params.merge(body: result.body, action: result.action, author: current_account))
    else # :passthrough
      @message = @conversation.messages.new(message_params.merge(author: current_account))
    end
    # Persist :pending so the bubble broadcasts with a "processing" player until the
    # transcode finishes (mirrors lazy image variants).
    @message.voice_note_status = :pending if @message.voice_note.attached?
    # MessagePolicy#create? delegates to ConversationPolicy#show? — participant-only.
    authorize! @message, to: :create?

    if @message.save
      # Persist @-mentions before fan-out/broadcast so both read the durable rows:
      # the broadcast highlights them and FanOutUnreadJob flags the mention badge.
      ResolveMentions.call(@message)
      # Variants off the request path — never inline (scalability/CLAUDE.md).
      ProcessMessageImagesJob.perform_later(@message.id) if @message.images.attached?
      # Voice-note transcode is heavy → `default` queue, NOT `realtime`: it must not
      # block delivery. The message is already broadcast with a "processing" player.
      TranscodeVoiceNoteJob.perform_later(@message.id) if @message.voice_note.attached?
      # Live delivery (DM-2): the broadcast appends the bubble for every subscriber
      # (both participants, sender included), so the POST response only resets the
      # composer — mirrors MessagesController + BroadcastRoomMessageJob.
      BroadcastConversationMessageJob.perform_later(@message.id)
      # Increment unread counters at recipients (never the author) + push badges.
      FanOutUnreadJob.perform_later(@message.id)
      # Email the OFFLINE participant(s) (badge only reaches the connected). 60s
      # grace: re-checks presence at delivery, so a brief reload isn't emailed.
      NotifyOfflineRecipientsJob.set(wait: 60.seconds).perform_later(@message.id)
      respond_to(&:turbo_stream)
    else
      respond_to do |format|
        format.turbo_stream { render :create, status: :unprocessable_entity }
      end
    end
  end

  # Edit own DM (author-only — MessagePolicy#update?). Body only; images untouched.
  # Recompute individual mentions on the new body (no collective scope in DMs, so no
  # ResolveMentionScope) and do NOT re-run FanOutUnreadJob. UI updates for both
  # participants via the broadcast replace.
  def update
    @message = @conversation.messages.find(params[:id])
    authorize! @message, to: :update?

    if @message.update(edit_params.merge(edited_at: Time.current))
      @message.mentions.delete_all # drop stale individual mentions before re-resolving
      ResolveMentions.call(@message)
      BroadcastMessageUpdateJob.perform_later(@message.id)
      head :no_content
    else
      render plain: @message.errors.full_messages.to_sentence, status: :unprocessable_entity
    end
  end

  # Soft delete (author-only in DMs — MessagePolicy#destroy? has no role path for a
  # Conversation). The row stays for audit; the tombstone reaches both participants
  # via the broadcast replace.
  def destroy
    @message = @conversation.messages.find(params[:id])
    authorize! @message, to: :destroy?
    @message.soft_delete!
    BroadcastMessageUpdateJob.perform_later(@message.id)

    head :no_content
  end

  private

  # Ephemeral, sender-only feedback for an action/unknown command: reset the composer
  # and toast via the flash container (flash.now — one-shot Turbo Stream, no redirect).
  # Gate on the conversation's show? (participant-only) — this both authorizes command
  # use to a participant and satisfies the verify_authorized after_action on this early
  # return (no message is built/authorized here).
  def render_command_result(result)
    authorize! @conversation, to: :show?
    flash.now[result.error ? :alert : :notice] = result.error || result.notice
    respond_to do |format|
      format.turbo_stream { render :command }
    end
  end

  def set_conversation
    @conversation = Conversation.find(params[:conversation_id])
  end

  def message_params
    params.require(:message).permit(:body, :voice_note, images: [], documents: [])
  end

  def edit_params
    params.require(:message).permit(:body)
  end
end
