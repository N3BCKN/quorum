class Admin::RoomsController < Admin::BaseController
  # Admins manage EVERY room in the channel, including rooms gated above their own
  # rank — so do NOT use authorized_scope here (that filters by the viewer's rank).
  # The namespace-wide manage? gate already authorizes this listing.
  def index
    @rooms = @channel.rooms.order(:position)
  end
end
