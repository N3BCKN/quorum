module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_account

    def connect
      self.current_account = find_verified_account
    end

    private

    # Mirrors Authentication#find_session_by_cookie: the connection is the same
    # signed session cookie the HTTP side uses. No session → reject the socket.
    def find_verified_account
      session = Session.find_by(id: cookies.signed[:session_id]) if cookies.signed[:session_id]
      session&.account || reject_unauthorized_connection
    end
  end
end
