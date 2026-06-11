class AddPostPolicyToRooms < ActiveRecord::Migration[8.1]
  def change
    # Orthogonal to min_role (entry gate): controls who can POST. default 0
    # (everyone) preserves existing rooms' behavior. NOT NULL — always set.
    add_column :rooms, :post_policy, :integer, null: false, default: 0
    # NOT VALID: brief metadata-only lock; validated in ValidateDeferredConstraints.
    add_check_constraint :rooms, "post_policy IN (0, 1, 2)", name: "rooms_post_policy_range", validate: false
  end
end
