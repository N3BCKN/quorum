module ApplicationCable
  class Channel < ActionCable::Channel::Base
    # Action Policy in channels: `allowed_to?` resolves against the connection's
    # current_account, so stream authorization goes through the same policies as
    # the HTTP side (CLAUDE.md: never inline rank/ban checks).
    include ActionPolicy::Behaviour

    authorize :account, through: :current_account
  end
end
