# Lifts a ban: flips Membership#status back to active. Ban audit rows are left
# intact (append-only history) — re-banning later simply writes a new Ban row.
class UnbanMembership
  attr_reader :error

  def initialize(membership:)
    @membership = membership
  end

  def call
    if @membership.status_active?
      @error = "Member is not banned."
      return false
    end

    @membership.update!(status: :active)
    true
  rescue ActiveRecord::RecordInvalid => e
    @error = e.message
    false
  end
end
