# frozen_string_literal: true

# ─────────────────────────────────────────────────────────────────────────────
# Large-volume, realistic test-data generator (SUPPLEMENTS db/seeds.rb).
#
# Run with:  bin/rails seed:large
# Goal: fill the dev DB with a production-shaped, *skewed* dataset so we can test
# performance (N+1, hot `messages` table, cursor pagination, fan-out) instead of
# the ~9 demo rows the base seed creates.
#
# This is DATA ONLY. It never touches models/migrations/app logic, never mass-
# generates Active Storage blobs, and never replaces the base seed (the known
# logins admin/mod/member@quorum.test survive).
#
# Everything heavy goes through insert_all in batches (no validations/callbacks),
# so we set enums, password_digest, and timestamps explicitly. The single counter
# cache (channels.memberships_count) is backfilled with one SQL UPDATE.
# `messages.body_tsv` is a generated column and is deliberately never inserted.
#
# Tunables (ENV, sane defaults):
#   SEED_ACCOUNTS=6000  SEED_CHANNELS=1000  SEED_MSG_TOTAL=500000
#   SEED_BATCH=5000  SEED_SCALE=1  SEED_ATTACHMENTS=1  SEED_FORCE=0  SEED_RANDOM=1234
# ─────────────────────────────────────────────────────────────────────────────

require "ffaker"
require "bcrypt"

module LargeSeed
  module_function

  # ── small helpers ──────────────────────────────────────────────────────────

  def weighted(rng, pairs)
    total = pairs.sum { |_, w| w }
    r = rng.rand * total
    pairs.each { |v, w| return v if (r -= w) < 0 }
    pairs.last.first
  end

  def ago(now, rng, max_days)
    now - (rng.rand * max_days * 86_400.0)
  end

  def between(rng, from, to)
    return to if to <= from
    from + rng.rand * (to - from)
  end

  def progress(label, done, total, t0)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
    puts format("  %-22s %9d / %-9d  (%5.1fs)", label, done, total, elapsed)
  end

  # ── entry point ────────────────────────────────────────────────────────────

  def run!
    cfg = config
    guard!(cfg)

    rng = Random.new(cfg[:random_seed])
    srand(cfg[:random_seed]) # ffaker draws from Kernel#rand
    now = Time.current
    t0  = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    prev_logger = ActiveRecord::Base.logger
    ActiveRecord::Base.logger = nil # silence the per-statement firehose

    pools = build_content_pools
    stats = Hash.new(0)

    puts "▶ Large seed starting — accounts=#{cfg[:accounts]} channels=#{cfg[:channels]} " \
         "msg_total≈#{cfg[:msg_total]} batch=#{cfg[:batch]} attachments=#{cfg[:attachments]}"

    accounts          = seed_accounts(cfg, rng, now, t0, stats)
    name_by_id        = accounts.to_h { |a| [ a[:id], a[:account_name] ] }
    created_by_id     = accounts.to_h { |a| [ a[:id], a[:created_at] ] }
    account_ids       = accounts.map { |a| a[:id] }

    channels          = seed_channels(cfg, rng, now, t0, stats, account_ids)
    channel_members, giant_channel_ids =
      seed_memberships(cfg, rng, now, t0, stats, channels, account_ids, created_by_id)
    rooms             = seed_rooms(cfg, rng, now, t0, stats, channels, giant_channel_ids)

    room_max_msg_id   = seed_messages(cfg, rng, now, t0, stats, rooms, channel_members,
                                      name_by_id, pools, giant_channel_ids)

    seed_direct_messages(cfg, rng, now, t0, stats, channel_members, pools)
    seed_room_reads(cfg, rng, now, t0, stats, rooms, room_max_msg_id)
    seed_attachments(cfg, rng, t0, stats, account_ids) if cfg[:attachments]

    report(stats, t0, now)
  ensure
    ActiveRecord::Base.logger = prev_logger if defined?(prev_logger)
  end

  # ── configuration & guard ───────────────────────────────────────────────────

  def config
    scale = (ENV["SEED_SCALE"] || "1").to_f
    {
      accounts:    ((ENV["SEED_ACCOUNTS"] || 6000).to_i * scale).round,
      channels:    ((ENV["SEED_CHANNELS"] || 1000).to_i * scale).round,
      msg_total:   ((ENV["SEED_MSG_TOTAL"] || 500_000).to_i * scale).round,
      batch:       (ENV["SEED_BATCH"] || 5000).to_i,
      attachments: ENV.fetch("SEED_ATTACHMENTS", "1") != "0",
      force:       ENV["SEED_FORCE"] == "1",
      random_seed: (ENV["SEED_RANDOM"] || 1234).to_i,
      scale:       scale
    }
  end

  def guard!(cfg)
    return if cfg[:force]
    existing = Account.count
    return if existing <= 1000

    abort <<~MSG
      ✗ Aborting: the DB already has #{existing} accounts — this seed is ADDITIVE
        and would double the data. Re-run with SEED_FORCE=1 if that is intended,
        or reset the DB (bin/rails db:reset && bin/rails db:seed) first.
    MSG
  end

  # ── content pools (build ffaker strings ONCE, then sample) ───────────────────

  def build_content_pools
    {
      short: Array.new(400) { FFaker::Lorem.sentence },
      long:  Array.new(150) { FFaker::Lorem.paragraph },
      bio:   Array.new(120) { FFaker::Job.title + " — " + FFaker::Lorem.sentence },
      status: %w[Heads-down Out-for-lunch In-a-meeting On-vacation Working-remotely
                 Focusing Available Commuting Coffee-break Deep-work].freeze
    }
  end

  ROOM_NAMES = %w[general announcements random dev design product support sales
                  marketing engineering watercooler incidents releases standup
                  help leadership finance legal ops research onboarding].freeze

  # ── phase 1: accounts ────────────────────────────────────────────────────────

  def seed_accounts(cfg, rng, now, t0, stats)
    puts "● accounts"
    digest = BCrypt::Password.create("password123") # one hash, reused — all bulk accounts log in
    tzs = ActiveSupport::TimeZone.all.map(&:name)
    accounts = []
    buffer = []

    cfg[:accounts].times do |i|
      base = FFaker::Internet.user_name.downcase.gsub(/[^a-z0-9._-]/, "")
      base = "user" if base.empty?
      handle = "#{base}.#{i}"
      created = ago(now, rng, 730)

      buffer << {
        account_name:  handle,
        email:         "#{handle}@example.com",
        password_digest: digest,
        status:        weighted(rng, [ [ 0, 30 ], [ 1, 15 ], [ 2, 10 ], [ 3, 45 ] ]), # online/away/dnd/offline
        bio:           (rng.rand < 0.30 ? cfg_pool_bio(rng) : nil),
        custom_status: (rng.rand < 0.25 ? "Heads-down" : nil),
        location:      (rng.rand < 0.20 ? FFaker::Address.city : nil),
        website_url:   (rng.rand < 0.12 ? "https://#{FFaker::Internet.domain_name}" : nil),
        github_url:    (rng.rand < 0.10 ? "https://github.com/#{base}" : nil),
        linkedin_url:  (rng.rand < 0.08 ? "https://www.linkedin.com/in/#{base}" : nil),
        timezone:      (rng.rand < 0.20 ? tzs.sample(random: rng) : nil),
        birth_year:    (rng.rand < 0.15 ? rng.rand(1955..2006) : nil),
        created_at:    created,
        updated_at:    created
      }

      if buffer.size >= cfg[:batch]
        accounts.concat(flush_accounts(buffer))
        progress("accounts", accounts.size, cfg[:accounts], t0)
        buffer.clear
      end
    end
    accounts.concat(flush_accounts(buffer)) unless buffer.empty?
    progress("accounts", accounts.size, cfg[:accounts], t0)
    stats[:accounts] = accounts.size
    accounts
  end

  # tiny indirection so the bio pool is sampled (kept here to keep the row hash tidy)
  def cfg_pool_bio(rng)
    @bio_pool ||= Array.new(120) { FFaker::Job.title + " — " + FFaker::Lorem.sentence }
    @bio_pool.sample(random: rng)
  end

  def flush_accounts(buffer)
    return [] if buffer.empty?
    ids = Account.insert_all(buffer, returning: %w[id]).rows.flatten
    ids.each_with_index.map { |id, idx| { id: id, account_name: buffer[idx][:account_name], created_at: buffer[idx][:created_at] } }
  end

  # ── phase 2: channels ────────────────────────────────────────────────────────

  def seed_channels(cfg, rng, now, t0, stats, account_ids)
    puts "● channels"
    channels = []
    buffer = []

    cfg[:channels].times do |i|
      name = FFaker::Company.name
      slug = "#{name.parameterize}-#{i}"
      slug = "channel-#{i}" if slug.start_with?("-")
      created = ago(now, rng, 700)
      archived = (rng.rand < 0.03 ? between(rng, created, now) : nil)
      owner = account_ids.sample(random: rng)

      buffer << {
        name:        name,
        slug:        slug,
        owner_id:    owner,
        visibility:  (rng.rand < 0.70 ? 0 : 1), # public / private
        description: (rng.rand < 0.40 ? FFaker::Company.catch_phrase[0, 480] : nil),
        archived_at: archived,
        created_at:  created,
        updated_at:  created
      }

      if buffer.size >= cfg[:batch]
        channels.concat(flush_channels(buffer))
        progress("channels", channels.size, cfg[:channels], t0)
        buffer.clear
      end
    end
    channels.concat(flush_channels(buffer)) unless buffer.empty?
    progress("channels", channels.size, cfg[:channels], t0)
    stats[:channels] = channels.size
    channels
  end

  def flush_channels(buffer)
    return [] if buffer.empty?
    ids = Channel.insert_all(buffer, returning: %w[id]).rows.flatten
    ids.each_with_index.map do |id, idx|
      { id: id, created_at: buffer[idx][:created_at], owner_id: buffer[idx][:owner_id] }
    end
  end

  # ── phase 3: memberships (POWER-LAW) + counter backfill ──────────────────────

  def seed_memberships(cfg, rng, now, t0, stats, channels, account_ids, created_by_id)
    puts "● memberships (skewed: giants / mid / long tail)"
    shuffled = channels.shuffle(random: rng)
    giant_count = [ 5, shuffled.size ].min
    mid_count   = (shuffled.size * 0.10).round
    giants = shuffled[0, giant_count]
    mids   = shuffled[giant_count, mid_count] || []
    tier_of = {}
    giants.each { |c| tier_of[c[:id]] = :giant }
    mids.each   { |c| tier_of[c[:id]] = :mid }

    channel_members = {}
    giant_channel_ids = giants.map { |c| c[:id] }.to_set
    buffer = []
    total = channels.size
    done = 0
    pool_size = account_ids.size

    channels.each do |ch|
      size =
        case tier_of[ch[:id]]
        when :giant then rng.rand(300..800)
        when :mid   then rng.rand(30..120)
        else             rng.rand(1..5)
        end
      size = [ size, pool_size ].min

      members = account_ids.sample(size, random: rng)
      members[0] = ch[:owner_id] unless members.include?(ch[:owner_id]) # owner is always a member
      channel_members[ch[:id]] = members

      members.each_with_index do |acct, idx|
        role =
          if acct == ch[:owner_id] then 2 # owner → admin
          else weighted(rng, [ [ 0, 90 ], [ 1, 8 ], [ 2, 2 ] ]) # member/moderator/admin
          end
        joined = between(rng, [ ch[:created_at], created_by_id[acct] || ch[:created_at] ].max, now)
        buffer << {
          account_id:   acct,
          channel_id:   ch[:id],
          display_name: FFaker::Name.name, # per-channel name — deliberately ≠ account_name
          role:         role,
          status:       0, # active
          joined_at:    joined,
          created_at:   joined,
          updated_at:   joined
        }
      end

      if buffer.size >= cfg[:batch]
        Membership.insert_all(buffer)
        stats[:memberships] += buffer.size
        buffer.clear
      end
      done += 1
      progress("memberships", done, total, t0) if (done % 200).zero?
    end
    unless buffer.empty?
      Membership.insert_all(buffer)
      stats[:memberships] += buffer.size
    end

    # Backfill the only counter cache in the schema with a single statement.
    ActiveRecord::Base.connection.execute(<<~SQL.squish)
      UPDATE channels
         SET memberships_count = sub.cnt
        FROM (SELECT channel_id, COUNT(*) AS cnt FROM memberships GROUP BY channel_id) sub
       WHERE channels.id = sub.channel_id
    SQL
    progress("memberships", done, total, t0)
    puts "  ↳ backfilled channels.memberships_count"
    [ channel_members, giant_channel_ids ]
  end

  # ── phase 4: rooms ───────────────────────────────────────────────────────────

  def seed_rooms(cfg, rng, now, t0, stats, channels, giant_channel_ids)
    puts "● rooms"
    rooms = []
    buffer = []

    channels.each do |ch|
      giant = giant_channel_ids.include?(ch[:id])
      n = giant ? rng.rand(6..10) : weighted(rng, [ [ 1, 50 ], [ 2, 30 ], [ 3, 14 ], [ 5, 6 ] ])
      names = (%w[general] + ROOM_NAMES.shuffle(random: rng)).uniq.first(n)

      names.each_with_index do |name, pos|
        created = between(rng, ch[:created_at], between(rng, ch[:created_at], now))
        buffer << {
          channel_id:  ch[:id],
          name:        name.capitalize,
          slug:        name, # ROOM_NAMES are already [a-z0-9-]; unique within channel
          min_role:    weighted(rng, [ [ nil, 80 ], [ 1, 12 ], [ 2, 8 ] ]),
          post_policy: (name == "announcements" ? 1 : weighted(rng, [ [ 0, 82 ], [ 1, 12 ], [ 2, 6 ] ])),
          position:    pos,
          created_at:  created,
          updated_at:  created,
          _giant:      giant # internal marker, stripped before insert
        }
      end

      if buffer.size >= cfg[:batch]
        rooms.concat(flush_rooms(buffer))
        buffer.clear
      end
    end
    rooms.concat(flush_rooms(buffer)) unless buffer.empty?
    stats[:rooms] = rooms.size
    progress("rooms", rooms.size, rooms.size, t0)
    rooms
  end

  def flush_rooms(buffer)
    return [] if buffer.empty?
    giants = buffer.map { |r| r.delete(:_giant) }
    ids = Room.insert_all(buffer, returning: %w[id]).rows.flatten
    ids.each_with_index.map do |id, idx|
      { id: id, channel_id: buffer[idx][:channel_id], created_at: buffer[idx][:created_at], giant: giants[idx] }
    end
  end

  # ── phase 5: messages (POWER-LAW) + inline reactions & mentions ──────────────

  def seed_messages(cfg, rng, now, t0, stats, rooms, channel_members, name_by_id, pools, _giant_channel_ids)
    puts "● messages (power-law; tens of thousands in a few rooms) + reactions + mentions"
    target = cfg[:msg_total]

    # Assign per-room message counts. A few giant rooms dominate; then fill the
    # rest with a skewed distribution until we reach the target; remainder = 0.
    giant_rooms = rooms.select { |r| r[:giant] }.sample([ 4, rooms.count { |r| r[:giant] } ].min, random: rng)
    giant_ids = giant_rooms.map { |r| r[:id] }.to_set
    counts = {}
    running = 0
    # Giants are "tens of thousands" at full scale, but capped to a fraction of the
    # target so a small SEED_MSG_TOTAL (smoke tests) stays fast instead of overshooting.
    giant_cap = [ (target * 0.12).round, 1 ].max
    giant_rooms.each do |r|
      c = [ rng.rand(35_000..50_000), giant_cap ].min
      counts[r[:id]] = c
      running += c
    end

    non_giant = rooms.reject { |r| giant_ids.include?(r[:id]) }.shuffle(random: rng)
    non_giant.each do |r|
      break if running >= target
      c = weighted(rng, [ [ 0, 55 ], [ :tiny, 25 ], [ :small, 15 ], [ :big, 5 ] ])
      c = case c
      when :tiny  then rng.rand(1..30)
      when :small then rng.rand(30..400)
      when :big   then rng.rand(400..2500)
      else 0
      end
      next if c.zero?
      c = [ c, target - running ].min
      counts[r[:id]] = c
      running += c
    end

    # The skewed distribution above can exhaust rooms before reaching the target
    # (most rooms draw 0). Top up by adding "big"-tier bumps to random non-giant
    # rooms until we land within ~2% of the target, so the default reliably ≈ target.
    until running >= target * 0.98 || non_giant.empty?
      r = non_giant.sample(random: rng)
      bump = [ rng.rand(400..2500), target - running ].min
      break if bump <= 0
      counts[r[:id]] = (counts[r[:id]] || 0) + bump
      running += bump
    end

    msg_buf = []
    msg_meta = []        # parallel to msg_buf: per-row {mention:, reactions:[]}
    reaction_buf = []
    mention_buf = []
    room_max_msg_id = {}
    done_rooms = 0

    flush_msgs = lambda do
      next if msg_buf.empty?
      ids = Message.insert_all(msg_buf, returning: %w[id]).rows.flatten
      ids.each_with_index do |mid, idx|
        meta = msg_meta[idx]
        room_max_msg_id[meta[:room_id]] = mid if mid > (room_max_msg_id[meta[:room_id]] || 0)
        if meta[:mention]
          mention_buf << { account_id: meta[:mention], message_id: mid,
                           created_at: msg_buf[idx][:created_at], updated_at: msg_buf[idx][:created_at] }
        end
        meta[:reactions].each do |acct, emoji|
          reaction_buf << { account_id: acct, message_id: mid, emoji: emoji,
                            created_at: msg_buf[idx][:created_at], updated_at: msg_buf[idx][:created_at] }
        end
      end
      stats[:messages] += msg_buf.size
      msg_buf.clear
      msg_meta.clear
      if reaction_buf.size >= cfg[:batch]
        Reaction.insert_all(reaction_buf); stats[:reactions] += reaction_buf.size; reaction_buf.clear
      end
      if mention_buf.size >= cfg[:batch]
        Mention.insert_all(mention_buf); stats[:mentions] += mention_buf.size; mention_buf.clear
      end
    end

    rooms.each do |room|
      n = counts[room[:id]] || 0
      next if n.zero?
      members = channel_members[room[:channel_id]] || []
      next if members.empty?
      span = [ now - room[:created_at], 1.0 ].max

      n.times do |j|
        author = members.sample(random: rng)
        created = room[:created_at] + span * (j + rng.rand) / n
        created = now if created > now

        # ~12% mention a *different* real member of the room
        mention_id = nil
        handle = nil
        if members.size > 1 && rng.rand < 0.12
          mention_id = (members - [ author ]).sample(random: rng)
          handle = name_by_id[mention_id]
        end

        edited  = (rng.rand < 0.05 ? between(rng, created, now) : nil)
        deleted = (edited.nil? && rng.rand < 0.03 ? between(rng, created, now) : nil)

        # reactions on ~15% of messages: distinct members, emoji from the allowlist
        reactions = []
        if rng.rand < 0.15
          k = [ rng.rand(1..8), members.size ].min
          members.sample(k, random: rng).each { |acct| reactions << [ acct, Reaction::EMOJI.sample(random: rng) ] }
        end

        msg_buf << {
          author_id:        author,
          body:             build_body(rng, pools, handle),
          messageable_id:   room[:id],
          messageable_type: "Room",
          mention_scope:    0,
          edited_at:        edited,
          deleted_at:       deleted,
          created_at:       created,
          updated_at:       edited || created
        }
        msg_meta << { room_id: room[:id], mention: mention_id, reactions: reactions }
        flush_msgs.call if msg_buf.size >= cfg[:batch]
      end

      done_rooms += 1
      progress("messages", stats[:messages], target, t0) if (done_rooms % 100).zero? || n > 5000
    end

    flush_msgs.call
    Reaction.insert_all(reaction_buf) && (stats[:reactions] += reaction_buf.size) unless reaction_buf.empty?
    Mention.insert_all(mention_buf) && (stats[:mentions] += mention_buf.size) unless mention_buf.empty?
    progress("messages", stats[:messages], target, t0)
    puts "  ↳ reactions=#{stats[:reactions]} mentions=#{stats[:mentions]}"
    room_max_msg_id
  end

  def build_body(rng, pools, mention_handle)
    r = rng.rand
    body =
      if r < 0.50 then pools[:short].sample(random: rng)
      elsif r < 0.80 then "#{pools[:short].sample(random: rng)} #{pools[:short].sample(random: rng)}"
      else pools[:long].sample(random: rng)
      end
    body = "**#{body.split.first(3).join(' ')}** #{body}" if rng.rand < 0.15      # bold
    body += "\n- first point\n- second point\n`example()`" if rng.rand < 0.10     # list + code
    body = "@#{mention_handle} #{body}" if mention_handle
    body
  end

  # ── phase 7: direct messages (skewed; most users few/zero) ───────────────────

  def seed_direct_messages(cfg, rng, now, t0, stats, channel_members, pools)
    puts "● direct messages (pairs that share a channel)"
    dm_target = (2000 * cfg[:scale]).round
    all_members = channel_members.values
    dm_active = all_members.flatten.uniq.sample([ (channel_members.values.flatten.uniq.size * 0.20).round, 1 ].max, random: rng).to_set

    # Build distinct pairs (and a few groups) drawn from shared-channel members.
    pairs = {} # "min-max" => [a, b]
    groups = []
    channel_members.values.shuffle(random: rng).each do |members|
      eligible = members.select { |m| dm_active.include?(m) }
      next if eligible.size < 2
      n_pairs = rng.rand(0..[ eligible.size, 4 ].min)
      n_pairs.times do
        a, b = eligible.sample(2, random: rng)
        next if a == b
        key = [ a, b ].minmax.join("-")
        pairs[key] ||= [ a, b ]
      end
      groups << eligible.sample(rng.rand(3..6), random: rng) if eligible.size >= 3 && rng.rand < 0.02 && groups.size < (30 * cfg[:scale]).round
      break if pairs.size >= dm_target
    end

    # Conversations (direct + group), captured with their participant lists.
    convos = [] # {id, participants, created}
    buf = []
    meta = []
    flush_convos = lambda do
      next if buf.empty?
      ids = Conversation.insert_all(buf, returning: %w[id]).rows.flatten
      ids.each_with_index { |id, idx| convos << { id: id, participants: meta[idx][:participants], created: buf[idx][:created_at] } }
      stats[:conversations] += buf.size
      buf.clear
      meta.clear
    end

    pairs.each_value do |(a, b)|
      created = ago(now, rng, 365)
      buf << { kind: 0, participants_key: [ a, b ].minmax.join("-"), created_at: created, updated_at: created }
      meta << { participants: [ a, b ] }
      flush_convos.call if buf.size >= cfg[:batch]
    end
    groups.each do |members|
      created = ago(now, rng, 365)
      buf << { kind: 1, participants_key: nil, created_at: created, updated_at: created }
      meta << { participants: members.uniq }
      flush_convos.call if buf.size >= cfg[:batch]
    end
    flush_convos.call

    # Messages + participants per conversation. Conversations are small, so one
    # insert_all per conversation gives us the full id list for the read cursor.
    participant_buf = []
    convos.each_with_index do |conv, i|
      authors = conv[:participants]
      length = rng.rand < 0.90 ? rng.rand(1..20) : rng.rand(20..300)
      span = [ now - conv[:created], 1.0 ].max
      rows = Array.new(length) do |j|
        created = conv[:created] + span * (j + rng.rand) / length
        created = now if created > now
        { author_id: authors.sample(random: rng), body: build_body(rng, pools, nil),
          messageable_id: conv[:id], messageable_type: "Conversation", mention_scope: 0,
          edited_at: nil, deleted_at: nil, created_at: created, updated_at: created }
      end
      msg_ids = Message.insert_all(rows, returning: %w[id]).rows.flatten
      stats[:dm_messages] += msg_ids.size
      last_id = msg_ids.last

      authors.each do |acct|
        # ~70% have read to the latest; the rest keep some unread (earlier id or nil)
        last_read = if rng.rand < 0.70 then last_id
        elsif msg_ids.size > 1 then msg_ids.sample(random: rng)
        else nil
        end
        participant_buf << { account_id: acct, conversation_id: conv[:id], last_read_message_id: last_read,
                             created_at: conv[:created], updated_at: conv[:created] }
      end
      if participant_buf.size >= cfg[:batch]
        ConversationParticipant.insert_all(participant_buf); participant_buf.clear
      end
      progress("dm conversations", i + 1, convos.size, t0) if ((i + 1) % 500).zero?
    end
    ConversationParticipant.insert_all(participant_buf) unless participant_buf.empty?
    progress("dm conversations", convos.size, convos.size, t0)
    puts "  ↳ conversations=#{stats[:conversations]} dm_messages=#{stats[:dm_messages]}"
  end

  # ── phase 8: read state / unread (room_reads) ────────────────────────────────

  def seed_room_reads(cfg, rng, now, t0, stats, rooms, room_max_msg_id)
    puts "● room reads (unread badges)"
    buf = []
    rooms_with_msgs = rooms.select { |r| room_max_msg_id[r[:id]] }
    rooms_with_msgs.each do |room|
      max_id = room_max_msg_id[room[:id]]
      # Bound work per room — sample up to 50 memberships of the room's channel.
      Membership.where(channel_id: room[:channel_id]).limit(50).pluck(:id).each do |mid|
        next if rng.rand > 0.5 # only half the sampled memberships get an explicit cursor
        last_read = rng.rand < 0.60 ? max_id : nil # read-to-latest, or nil = all unread
        buf << { membership_id: mid, room_id: room[:id], last_read_message_id: last_read,
                 created_at: now, updated_at: now }
      end
      if buf.size >= cfg[:batch]
        RoomRead.insert_all(buf, unique_by: %i[membership_id room_id])
        stats[:room_reads] += buf.size
        buf.clear
      end
    end
    unless buf.empty?
      RoomRead.insert_all(buf, unique_by: %i[membership_id room_id])
      stats[:room_reads] += buf.size
    end
    progress("room_reads", stats[:room_reads], stats[:room_reads], t0)
  end

  # ── phase 9: Active Storage — minimal, via the normal API ─────────────────────

  def seed_attachments(cfg, rng, t0, stats, account_ids)
    puts "● attachments (minimal — real fixtures, gitignored storage/)"
    avatar = Rails.root.join("spec/fixtures/files/avatar.png")
    pdf    = Rails.root.join(".playwright-mcp/test-document.pdf")

    unless File.exist?(avatar)
      puts "  ↳ skipped: #{avatar} not found"
      return
    end

    # ~150 avatars on random accounts (most accounts stay initials-fallback).
    Account.where(id: account_ids.sample([ 150, account_ids.size ].min, random: rng)).find_each do |acct|
      acct.avatar.attach(io: File.open(avatar), filename: "avatar.png", content_type: "image/png")
      stats[:avatars] += 1
    end

    # A handful of message attachments: ~15 images + ~5 documents.
    kept = Message.kept.where(messageable_type: "Room").limit(2000).pluck(:id).sample(20, random: rng)
    kept.first(15).each do |id|
      Message.find(id).images.attach(io: File.open(avatar), filename: "shared-image.png", content_type: "image/png")
      stats[:msg_images] += 1
    end
    if File.exist?(pdf)
      kept.last(5).each do |id|
        Message.find(id).documents.attach(io: File.open(pdf), filename: "report.pdf", content_type: "application/pdf")
        stats[:msg_docs] += 1
      end
    end
    progress("attachments", stats[:avatars] + stats[:msg_images] + stats[:msg_docs], 170, t0)
  end

  # ── final report + known-login verification ──────────────────────────────────

  def report(stats, t0, _now)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
    deleted = Message.where.not(deleted_at: nil).count
    puts "\n" + ("─" * 64)
    puts "✓ Large seed complete in #{format('%.1f', elapsed)}s"
    puts "  accounts        #{Account.count}"
    puts "  channels        #{Channel.count}  (archived #{Channel.archived.count})"
    puts "  rooms           #{Room.count}"
    puts "  memberships     #{Membership.count}"
    puts "  messages        #{Message.count}  (deleted/tombstone #{deleted})"
    puts "  reactions       #{Reaction.count}"
    puts "  mentions        #{Mention.count}"
    puts "  conversations   #{Conversation.count}  (group #{Conversation.kind_group.count})"
    puts "  conv. participants #{ConversationParticipant.count}"
    puts "  room_reads      #{RoomRead.count}"
    if stats[:avatars].to_i.positive? || stats[:msg_images].to_i.positive?
      puts "  attachments     avatars=#{stats[:avatars]} msg_images=#{stats[:msg_images]} msg_docs=#{stats[:msg_docs]}"
    end

    # Skew sanity — biggest channel / biggest room.
    top_ch = Channel.order(memberships_count: :desc).first
    top_room_id, top_room_n = Message.where(messageable_type: "Room").group(:messageable_id).order("count_all DESC").limit(1).count.first
    puts "  ↳ biggest channel: #{top_ch&.memberships_count} members; biggest room: #{top_room_n} messages (room ##{top_room_id})"

    puts ("─" * 64)
    puts "Verifying known logins survive…"
    %w[admin@quorum.test mod@quorum.test member@quorum.test].each do |email|
      acct = Account.find_by(email: email)
      ok = acct&.authenticate("password123")
      puts "  #{ok ? '✓' : '✗'} #{email} — #{ok ? 'login OK' : 'FAILED'}"
    end
    puts ("─" * 64)
  end
end

LargeSeed.run!
