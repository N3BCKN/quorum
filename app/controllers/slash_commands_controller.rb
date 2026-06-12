# Autocomplete for built-in slash commands. Returns an HTML fragment (rows rendered
# by SlashCommandSuggestionComponent) that slash_controller splices into the composer
# tooltip — markup stays server-side (design-system rule), mirroring MentionablesController.
#
# The list is STATIC and context-independent (the same closed set everywhere), so this
# is unscoped and authorizes no resource — it's a cosmetic hint. The real recognition
# and enforcement happen server-side in SlashCommandDispatcher when the message is sent.
class SlashCommandsController < ApplicationController
  # No resource to authorize: the suggestion list is the same public, in-code set for
  # every signed-in account. Authentication (composer is logged-in-only) is enough.
  skip_verify_authorized

  # Fires per keystroke (client-debounced) — cap it like the mention autocomplete so a
  # scripted client can't hammer it. Keyed by account, not IP (shared egress).
  rate_limit to: 60, within: 1.minute,
             by: -> { current_account&.id },
             with: -> { head :too_many_requests },
             store: Rails.application.config.x.rate_limit_store

  def index
    query = params[:q].to_s.downcase
    suggestions = SlashCommandDispatcher::COMMANDS.select { |command| command[:name].start_with?(query) }

    render SlashCommandSuggestionComponent.with_collection(suggestions), layout: false
  end
end
