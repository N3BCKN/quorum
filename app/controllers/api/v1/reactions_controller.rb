module Api
  module V1
    # Write endpoints for emoji reactions, the token-driven counterpart to the UI's
    # click-to-toggle ReactionsController. The API uses explicit REST verbs rather than
    # a toggle — POST ensures the reaction is present, DELETE ensures it is absent — so a
    # retrying bot converges to the intended state without flipping it. Both reuse the
    # Reaction model's emoji allowlist + per-account cap and the same BroadcastReactionJob,
    # so a reaction added via the API appears live for every stream subscriber.
    #
    # Authorization is MessagePolicy#react? (→ RoomPolicy#engage?: a locked room is
    # read-only; → ConversationPolicy#post?: a blocked user can't react to the blocker) —
    # the same single source of truth as the UI. Requires the "write" scope (any non-GET
    # is a write → require_scope rejects a read-only token with 403 before the action).
    #
    # The message is loaded through Message.searchable_by so an INACCESSIBLE message is
    # indistinguishable from a missing one (neutral 404) — no existence oracle. A
    # reader-but-not-reactor (e.g. a locked room) still loads the message and then gets a
    # 403 from react?, which is correct: they can see it, they just can't react.
    class ReactionsController < BaseController
      # Per-(token, message) cap on top of the global 60/min write bucket. Mirrors the
      # UI's per-(account, message) reaction throttle: a token can flip POST/DELETE on one
      # message to force a real broadcast each time (explicit verbs, not a no-op toggle),
      # so without this a single token could concentrate ~60 re-renders/min on one stream.
      REACTION_LIMIT = 30

      before_action :throttle_reaction!, only: %i[create destroy]
      before_action :set_message

      # POST /api/v1/messages/:message_id/reactions  body: { "emoji": "👍" }
      def create
        authorize! @message, to: :react?
        return render_deleted if @message.deleted?

        emoji = params.require(:emoji)
        begin
          # find_or_create_by! makes a repeat POST a no-op (the unique index already caps
          # duplicates); a non-allowlisted emoji or the 12-per-account cap raises
          # RecordInvalid → 422 { field: "emoji", code: ... }. Broadcast ONLY on a real
          # insert so a scripted re-POST can't amplify the fan-out.
          reaction = @message.reactions.find_or_create_by!(account: current_account, emoji: emoji)
          BroadcastReactionJob.perform_later(@message.id) if reaction.previously_new_record?
        rescue ActiveRecord::RecordNotUnique
          # find_or_create_by! is find-then-insert, not atomic: a concurrent double-POST
          # (a bot retrying through a timeout) can lose the race to the unique index. The
          # row exists, so return it idempotently as :created — and do NOT broadcast (the
          # winning request already did). Avoids a spurious 500 on a benign retry.
          reaction = @message.reactions.find_by!(account: current_account, emoji: emoji)
        end

        render json: { data: ReactionSerializer.new(reaction).as_json }, status: :created
      end

      # DELETE /api/v1/messages/:message_id/reactions/:emoji
      def destroy
        authorize! @message, to: :react?
        # No mutation/broadcast on a tombstone (mirrors create's guard) — the deleted row
        # renders no reaction bar. Idempotent: nothing to remove is still a 204.
        return head :no_content if @message.deleted?

        reaction = @message.reactions.find_by(account: current_account, emoji: params[:emoji])
        if reaction
          reaction.destroy
          BroadcastReactionJob.perform_later(@message.id)
        end

        head :no_content # idempotent: removing an absent reaction is a successful no-op
      end

      private

      # Boundary-scoped lookup: an inaccessible OR nonexistent message → RecordNotFound →
      # neutral 404 (no 403/404 existence oracle). Tombstones are NOT filtered here so the
      # per-action deleted? guards above can answer them consistently.
      def set_message
        @message = Message.searchable_by(current_account).find(params[:message_id])
      end

      # No reactions on a tombstone — the deleted-message row renders no bar (mirrors the UI).
      def render_deleted
        render_api_error(
          code: "unprocessable_entity",
          status: :unprocessable_entity,
          message: "Cannot react to a deleted message."
        )
      end

      # Reuses the Api::RateLimiting primitives (same Redis bucket family, window, and
      # Retry-After math as the global throttles) keyed by (token, message) so the limit
      # is per-stream, not per-token-global.
      def throttle_reaction!
        count = increment("api:react:#{@api_token.id}:#{params[:message_id]}:#{window_slot}")
        return if count.nil? || count <= REACTION_LIMIT

        render_api_error(
          code: "rate_limited",
          status: :too_many_requests,
          message: "Too many reactions on this message. Slow down and retry.",
          headers: { "Retry-After" => retry_after_seconds }
        )
      end
    end
  end
end
