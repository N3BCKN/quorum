# One workspace (Channel) card on the picker screen: icon tile, name, Owner badge,
# member count, and a hover arrow. Mirrors .claude/template/workspaces.html.
class WorkspaceCardComponent < ApplicationComponent
  def initialize(channel:, current_account:)
    @channel = channel
    @current_account = current_account
  end

  # Owner status is a plain FK comparison — no extra query.
  def owner?
    @current_account.present? && @channel.owner_id == @current_account.id
  end
end
