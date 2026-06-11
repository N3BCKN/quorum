class AddEmailInviteSingleUseConstraintToInvitations < ActiveRecord::Migration[8.1]
  def change
    # Defense-in-depth: an email-scoped invite (email present) must be single-use.
    # The model already enforces this; the constraint blocks any path that bypasses
    # the validation from ever persisting a multi-use email invite.
    # NOT VALID: brief metadata-only lock; validated in ValidateDeferredConstraints.
    add_check_constraint :invitations, "email IS NULL OR max_uses = 1", name: "invitations_email_single_use", validate: false
  end
end
