class Admin::MembersController < Admin::BaseController
  MEMBERS_PER_PAGE = 50

  # Keyset (cursor) pagination on the member list; total from the counter cache,
  # never COUNT(*) on the hot path (scalability rules). Mirrors ChannelsController#show.
  def index
    scope = @channel.memberships.includes(account: :avatar_attachment).order(:id)
    scope = scope.where("memberships.id > ?", params[:after].to_i) if params[:after].present?
    @memberships = scope.limit(MEMBERS_PER_PAGE).to_a
    @next_cursor = @memberships.last.id if @memberships.size == MEMBERS_PER_PAGE
    @members_count = @channel.memberships_count
    # Batched technical presence for the page — one pipelined Redis call.
    @online_ids = Presence.online_ids(@memberships.map(&:account_id))
  end

  # Change a member's rank. Validate the enum BEFORE assigning so bad input is a
  # clean 422, never an ArgumentError 500 (which would bypass the authorize! gate).
  # The desired role is assigned in-memory so MembershipPolicy#change_role? can
  # enforce the ceiling against it. Demotions auto-evict live sockets via the
  # Membership callback.
  def update
    @membership = @channel.memberships.find(params[:id])
    new_role = params.require(:membership).permit(:role)[:role]

    unless Membership.roles.key?(new_role)
      return respond_with_member(notice: nil, alert: "Invalid role.", status: :unprocessable_entity)
    end

    @membership.role = new_role
    authorize! @membership, to: :change_role?
    @membership.save!

    respond_with_member(notice: "Role updated.")
  end

  def ban
    @membership = @channel.memberships.find(params[:id])
    authorize! @membership, to: :ban?

    service = BanMembership.new(membership: @membership, banned_by: current_account, reason: params[:reason])
    if service.call
      respond_with_member(notice: "Member banned.")
    else
      respond_with_member(alert: service.error, status: :unprocessable_entity)
    end
  end

  def unban
    @membership = @channel.memberships.find(params[:id])
    authorize! @membership, to: :unban?

    service = UnbanMembership.new(membership: @membership)
    if service.call
      respond_with_member(notice: "Member unbanned.")
    else
      respond_with_member(alert: service.error, status: :unprocessable_entity)
    end
  end

  private

  # Replace just the affected row over Turbo Stream; fall back to a full redirect
  # for non-Turbo clients.
  def respond_with_member(notice: nil, alert: nil, status: :ok)
    respond_to do |format|
      format.turbo_stream do
        flash.now[:notice] = notice if notice
        flash.now[:alert] = alert if alert
        render :member, status: status
      end
      format.html do
        redirect_to channel_admin_members_path(@channel), notice: notice, alert: alert
      end
    end
  end
end
