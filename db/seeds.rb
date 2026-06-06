# Idempotent demo data for local development / visual QA of the app shell.
# Sign in as admin@quorum.test / password123 (full management) or
# member@quorum.test / password123 (plain member — restricted rooms hidden).
if Rails.env.local?
  admin = Account.find_or_create_by!(email: "admin@quorum.test") do |a|
    a.account_name = "admin"
    a.password = "password123"
  end
  moderator = Account.find_or_create_by!(email: "mod@quorum.test") do |a|
    a.account_name = "moderator"
    a.password = "password123"
  end
  member = Account.find_or_create_by!(email: "member@quorum.test") do |a|
    a.account_name = "member"
    a.password = "password123"
  end

  # Look up by name: Channel#generate_slug derives the slug, so we can't key on it.
  channel = Channel.find_or_create_by!(name: "Northbridge Capital") do |c|
    c.owner = admin
    c.visibility = :public
  end

  [ [ admin, :admin, "Amelia Ward" ], [ moderator, :moderator, "Paul Mitchell" ], [ member, :member, "Katherine Zane" ] ].each do |account, role, display_name|
    membership = channel.memberships.find_or_initialize_by(account: account)
    membership.update!(display_name: display_name, role: role)
  end

  [ [ "General", nil ], [ "Announcements", nil ], [ "Deals Q2", :moderator ], [ "Compliance", :admin ] ].each do |name, min_role|
    room = channel.rooms.find_or_initialize_by(slug: name.parameterize)
    room.name = name
    room.min_role = min_role
    room.save!
  end

  puts "Seeded #{Channel.count} channel(s), #{Room.count} room(s). Sign in: admin@quorum.test / password123"
end
