require "rails_helper"

RSpec.describe NotifyOfflineRecipientsJob, type: :job do
  # The throttle keys live in the shared unread Redis DB; transactional fixtures
  # roll back PG, not Redis. Default presence to confirmed-OFFLINE — the trigger
  # condition (Presence.offline? fails closed, so we stub it explicitly).
  before do
    Rails.application.config.x.unread_redis.with(&:flushdb)
    allow(Presence).to receive(:offline?).and_return(true)
  end

  let(:author)    { Account.create!(email: "author@example.com", password: "password123", account_name: "author") }
  let(:recipient) { Account.create!(email: "rcpt@example.com", password: "password123", account_name: "bob") }
  let(:channel)   { Channel.create!(name: "General", owner: author) }
  let(:room)      { channel.rooms.create!(name: "Open") }

  before do
    channel.memberships.create!(account: author, display_name: "Author", role: :admin)
    channel.memberships.create!(account: recipient, display_name: "Bob")
  end

  # A room message that @-mentions the recipient (durable Mention persisted, as the
  # controller does at send time).
  def mention_message
    msg = room.messages.create!(author: author, body: "ping @bob please")
    ResolveMentions.call(msg)
    msg
  end

  describe "mentions (room message)" do
    it "emails a mentioned recipient who is offline" do
      msg = mention_message
      expect { described_class.perform_now(msg.id) }
        .to have_enqueued_mail(NotificationMailer, :mention_email).once
    end

    it "does NOT email a mentioned recipient who is online (they have the badge)" do
      allow(Presence).to receive(:offline?).with(recipient.id).and_return(false)
      msg = mention_message
      expect { described_class.perform_now(msg.id) }
        .not_to have_enqueued_mail(NotificationMailer, :mention_email)
    end

    it "does NOT email a room member who was not mentioned (boundary)" do
      plain = room.messages.create!(author: author, body: "just chatting") # no @bob
      ResolveMentions.call(plain)
      expect { described_class.perform_now(plain.id) }
        .not_to have_enqueued_mail(NotificationMailer, :mention_email)
    end

    it "respects the mentions preference toggle" do
      recipient.update!(notification_preferences: { "mentions" => false })
      msg = mention_message
      expect { described_class.perform_now(msg.id) }
        .not_to have_enqueued_mail(NotificationMailer, :mention_email)
    end

    it "throttles a burst from the same source to one email" do
      first = mention_message
      second = mention_message
      expect do
        described_class.perform_now(first.id)
        described_class.perform_now(second.id)
      end.to have_enqueued_mail(NotificationMailer, :mention_email).once
    end

    it "does NOT email when presence is not confirmed offline (fail-closed gate)" do
      # Presence.offline? returns false on an unknown/degraded state.
      allow(Presence).to receive(:offline?).with(recipient.id).and_return(false)
      msg = mention_message
      expect { described_class.perform_now(msg.id) }
        .not_to have_enqueued_mail(NotificationMailer, :mention_email)
    end

    it "caps total emails per recipient per window across distinct sources" do
      # One mention per distinct room (distinct sources, so the per-source throttle
      # never fires); the global cap must still bound the total.
      messages = (1..(described_class::GLOBAL_MAX + 2)).map do |i|
        msg = channel.rooms.create!(name: "room#{i}").messages.create!(author: author, body: "ping @bob")
        ResolveMentions.call(msg)
        msg
      end
      expect do
        messages.each { |m| described_class.perform_now(m.id) }
      end.to have_enqueued_mail(NotificationMailer, :mention_email).exactly(described_class::GLOBAL_MAX).times
    end
  end

  describe "thread replies (root-author signal, THREADS-3)" do
    # author started the thread; recipient (Bob) replies into it.
    let(:root) { room.messages.create!(author: author, body: "let's discuss") }

    def reply_from(account, body: "good point")
      room.messages.create!(author: account, body: body, parent_message: root)
    end

    it "emails the offline root author about a reply (no @-mention needed)" do
      expect { described_class.perform_now(reply_from(recipient).id) }
        .to have_enqueued_mail(NotificationMailer, :thread_reply_email).once
    end

    it "does NOT email the root author when they are online" do
      allow(Presence).to receive(:offline?).with(author.id).and_return(false)
      expect { described_class.perform_now(reply_from(recipient).id) }
        .not_to have_enqueued_mail(NotificationMailer, :thread_reply_email)
    end

    it "does NOT email a root author who has lost room access since starting the thread (boundary)" do
      # author started `root` while a member; now their membership is banned. A reply must
      # not leak its preview to someone who can no longer read the room.
      reply = reply_from(recipient)
      author.memberships.find_by(channel: channel).update!(status: :banned)

      expect { described_class.perform_now(reply.id) }
        .not_to have_enqueued_mail(NotificationMailer, :thread_reply_email)
    end

    it "does NOT email when the replier IS the root author (no self-notify)" do
      expect { described_class.perform_now(reply_from(author).id) }
        .not_to have_enqueued_mail(NotificationMailer, :thread_reply_email)
    end

    it "respects the thread_replies preference toggle" do
      author.update!(notification_preferences: { "thread_replies" => false })
      expect { described_class.perform_now(reply_from(recipient).id) }
        .not_to have_enqueued_mail(NotificationMailer, :thread_reply_email)
    end

    it "dedups: a reply that ALSO @-mentions the root author sends only the mention email" do
      msg = reply_from(recipient, body: "ping @author look")
      ResolveMentions.call(msg)
      expect { described_class.perform_now(msg.id) }
        .to have_enqueued_mail(NotificationMailer, :mention_email).once
      # The thread-author branch defers to the higher-signal mention email.
      expect { described_class.perform_now(msg.id) }
        .not_to have_enqueued_mail(NotificationMailer, :thread_reply_email)
    end
  end

  describe "direct messages" do
    let(:conversation) do
      FindOrCreateDirectConversation.new(account: author, other: recipient).tap(&:call).conversation
    end

    it "emails the offline participant" do
      msg = conversation.messages.create!(author: author, body: "dm hi")
      expect { described_class.perform_now(msg.id) }
        .to have_enqueued_mail(NotificationMailer, :direct_message_email).once
    end

    it "does NOT email when the participant is online" do
      allow(Presence).to receive(:offline?).with(recipient.id).and_return(false)
      msg = conversation.messages.create!(author: author, body: "dm hi")
      expect { described_class.perform_now(msg.id) }
        .not_to have_enqueued_mail(NotificationMailer, :direct_message_email)
    end

    it "respects the direct_messages preference toggle" do
      recipient.update!(notification_preferences: { "direct_messages" => false })
      msg = conversation.messages.create!(author: author, body: "dm hi")
      expect { described_class.perform_now(msg.id) }
        .not_to have_enqueued_mail(NotificationMailer, :direct_message_email)
    end
  end
end
