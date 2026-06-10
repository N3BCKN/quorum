# A SHARED pin on a Message — visible to everyone with access to the message's
# room/conversation (distinct from SavedMessage, which is a PRIVATE per-account
# bookmark). One pin per message (unique index on message_id); `pinned_by` records
# who pinned it for attribution in the pinned panel. Authorization to create/destroy
# a pin lives in MessagePolicy#pin? (moderation in rooms, any participant in DMs) —
# never checked here.
class PinnedMessage < ApplicationRecord
  belongs_to :message
  belongs_to :pinned_by, class_name: "Account"
end
