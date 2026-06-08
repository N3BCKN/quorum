# An emoji reaction on a Message. Because Message is polymorphic (messageable is a
# Room or a Conversation), reactions work identically in rooms and DMs with no
# branching here. Toggle semantics live in ReactionsController; this model just
# guards the invariants: a known emoji, once per account per message.
class Reaction < ApplicationRecord
  # Curated allowlist — the SINGLE source of truth for the reaction set (model
  # validation, the emoji_picker popover, and specs all read this). Reactions are
  # a bounded set on purpose; a full searchable picker for inserting emoji into
  # message BODY is a separate concern (composer, slice R-3), not this list.
  # Easy to extend: append here and it flows everywhere.
  EMOJI = %w[
    👍 👎 ❤️ 🙌 🎉 😄 😂 😍 🤔 👀
    🔥 🚀 👏 ✅ ❌ 💯 🙏 😢 😮 😡
    🥳 🤝 💪 ⭐ ⚡ 💡 📌 ⏰ ✨ 😅
    😎 🤯 🫶 🤩 😴 🤷 🫡 💔 🐛 ⛔
  ].freeze

  belongs_to :message
  belongs_to :account

  validates :emoji, presence: true, inclusion: { in: EMOJI }
  # Mirrors the DB unique index on (message_id, account_id, emoji): one emoji per
  # account per message. The index is the hard guard against races; this gives a
  # clean validation error on the common path.
  validates :account_id, uniqueness: { scope: %i[message_id emoji] }
end
