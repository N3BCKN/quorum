class AddMinRoleCheckConstraintToRooms < ActiveRecord::Migration[8.1]
  def change
    # Defense-in-depth: min_role must be nil (open room) or a valid Membership#role
    # enum level (member:0 / moderator:1 / admin:2). Blocks a stray raw integer
    # from silently opening a restricted room.
    add_check_constraint :rooms, "min_role IS NULL OR min_role IN (0, 1, 2)", name: "rooms_min_role_range"
  end
end
