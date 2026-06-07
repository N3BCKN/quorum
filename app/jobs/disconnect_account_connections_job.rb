# Forcibly drops an account's live Action Cable connection(s). RoomChannel only
# authorizes at subscribe time, so a stale subscription would keep delivering
# messages after a ban/demotion. Disconnecting makes the client reconnect and
# re-run RoomChannel#subscribed, which re-applies RoomPolicy (and now rejects).
# Heavy-handed by design (drops all of the account's subscriptions); they
# transparently re-subscribe to the rooms they may still access.
class DisconnectAccountConnectionsJob < ApplicationJob
  queue_as :realtime

  def perform(account_id)
    account = Account.find_by(id: account_id)
    return unless account

    ActionCable.server.remote_connections.where(current_account: account).disconnect
  end
end
