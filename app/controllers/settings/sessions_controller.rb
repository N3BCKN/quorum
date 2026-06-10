class Settings::SessionsController < Settings::BaseController
  # Self-service remote sign-out. Every query is scoped through @account.sessions,
  # so a foreign session id is never in scope (find -> RecordNotFound/404) — that
  # structural scoping plus the policy below is what keeps this self-only.
  def index
    authorize! @account, to: :manage_sessions?
    @sessions = @account.sessions.order(created_at: :desc)
    @current_session_id = Current.session.id
  end

  # Revoke ONE other session. Deleting the row orphans that device's signed
  # session_id cookie: find_session_by_cookie can no longer resolve it, so the
  # device is bounced to login on its next request. Its live Action Cable socket
  # is dropped too (see #evict_live_sockets).
  def destroy
    authorize! @account, to: :manage_sessions?
    @account.sessions.find(params[:id]).destroy
    evict_live_sockets
    redirect_to settings_sessions_path, notice: "Signed out of that session."
  end

  # Revoke ALL sessions except the current one ("sign out everywhere else").
  def others
    authorize! @account, to: :manage_sessions?
    @account.sessions.where.not(id: Current.session.id).destroy_all
    evict_live_sockets
    redirect_to settings_sessions_path, notice: "Signed out of all other sessions."
  end

  private

  # A revoked device's open WebSocket is only re-checked on reconnect (the
  # Connection authorizes at connect time only). Drop the account's live sockets
  # so every client reconnects and re-runs find_verified_account: the revoked
  # device's session row is gone -> rejected, surviving devices re-subscribe
  # transparently. Same heavy-handed-but-correct eviction used after a ban.
  def evict_live_sockets
    DisconnectAccountConnectionsJob.perform_later(@account.id)
  end
end
