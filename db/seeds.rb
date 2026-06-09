# Idempotent demo data for local development / visual QA of the app shell.
# Sign in as admin@quorum.test / password123 (full management) or
# member@quorum.test / password123 (plain member — restricted rooms hidden).
if Rails.env.local?
  # account_name is the GLOBAL handle (the @-mention target) — keep it a person's
  # handle, NOT a rank word. Earlier seeds used "admin"/"moderator"/"member", which
  # collided with the rank names and made @-mentions read like ranks in the UI.
  # Assigned via update! (not just the create block) so already-seeded dev DBs are
  # corrected on the next run.
  admin = Account.find_or_create_by!(email: "admin@quorum.test") { |a| a.password = "password123" }
  admin.update!(account_name: "amelia.ward")
  moderator = Account.find_or_create_by!(email: "mod@quorum.test") { |a| a.password = "password123" }
  moderator.update!(account_name: "paul.mitchell")
  member = Account.find_or_create_by!(email: "member@quorum.test") { |a| a.password = "password123" }
  member.update!(account_name: "katherine.zane")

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

  # A few more channels so the rail shows multiple tiles (like the template),
  # not a single lonely pill. All three demo accounts join each.
  display_names = { admin => "Amelia Ward", moderator => "Paul Mitchell", member => "Katherine Zane" }
  [ "Meridian Legal", "Atlas Holdings", "Verra Partners" ].each do |channel_name|
    extra = Channel.find_or_create_by!(name: channel_name) do |c|
      c.owner = admin
      c.visibility = :public
    end
    [ [ admin, :admin ], [ moderator, :moderator ], [ member, :member ] ].each do |account, role|
      m = extra.memberships.find_or_initialize_by(account: account)
      m.update!(display_name: display_names[account], role: role)
    end
    room = extra.rooms.find_or_initialize_by(slug: "general")
    room.name = "General"
    room.save!
  end

  # Seed a timeline in #General so the message list + cursor pagination are
  # visible in QA. Idempotent: only fills an empty room (>50 to exercise scroll).
  general = channel.rooms.find_by(slug: "general")
  if general && general.messages.none?
    authors = [ admin, moderator, member ]
    bodies = [
      "Good morning — reminder we have the Q2 portfolio review at 11:00.",
      "Agenda: 1) fund performance, 2) Meridian deal status, 3) compliance risks.",
      "Thanks. I've added the updated valuation model — changes are in the discount-rate assumptions.",
      "From a compliance standpoint, two items to discuss on the Meridian deal.",
      "Sounds good. I'll prepare a short memo by end of day.",
      "Can we move the sync 30 minutes earlier?",
      "Works for me.",
      "Posted the deck in the shared drive."
    ]
    60.times do |i|
      Message.create!(
        messageable: general,
        author: authors[i % authors.size],
        body: bodies[i % bodies.size],
        created_at: 60.minutes.ago + i.minutes
      )
    end
  end

  # Self-heal orphaned avatars: an attachment row whose blob FILE is missing from
  # storage (storage/ is gitignored, so a fresh checkout / cleared storage leaves
  # the DB pointing at files that don't exist). `avatar.attached?` then returns true
  # and every surface renders a broken <img>. Purge those so the UI falls back to
  # initials. Idempotent — does nothing once storage and the DB agree.
  Account.where.associated(:avatar_attachment).find_each do |account|
    blob = account.avatar.blob
    next if blob && blob.service.exist?(blob.key)

    account.avatar.purge
    puts "Purged orphaned avatar for #{account.email} (blob file missing from storage)."
  end

  puts "Seeded #{Channel.count} channel(s), #{Room.count} room(s), #{Message.count} message(s). Sign in: admin@quorum.test / password123"
end
