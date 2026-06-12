class Membership < ApplicationRecord
  belongs_to :account
  belongs_to :channel, counter_cache: true
  has_many :room_reads, dependent: :delete_all

  enum :role, { member: 0, moderator: 1, admin: 2 }, default: :member
  enum :status, { active: 0, banned: 1 }, default: :active, prefix: true

  # Per-user favorite flag (favorited_at NULL = not favorited). Per-user because a
  # Membership is already per-(account, channel); backed by a partial index.
  scope :favorited, -> { where.not(favorited_at: nil) }

  # display_name is the per-channel identity (NOT Account#account_name).
  validates :display_name, presence: true
  validates :account_id, uniqueness: { scope: :channel_id, message: "is already a member of this channel" }

  # Real-time access is authorized only when a RoomChannel subscription opens.
  # When access is reduced (ban, demotion) or removed (leaving the channel),
  # drop the account's live connections so it re-subscribes and re-authorizes.
  # Blocks (not a shared method symbol) so the two :commit callbacks stay
  # distinct — Rails dedupes same-named callbacks on one chain.
  after_update_commit(if: :access_reduced?) { evict_realtime_connections }
  after_destroy_commit { evict_realtime_connections }
  # A banned member loses access to this channel but stays present in others, so we
  # clear ONLY this channel's presence dot (not the global Redis key). Without this,
  # their last "online" dot lingers for the channel's members until reload, because
  # the normal fan-out skips a no-longer-active membership.
  after_update_commit(if: :just_banned?) { clear_channel_presence }

  def favorited? = favorited_at.present?

  # Has this member dismissed the channel welcome? (welcomed_at NULL = not yet).
  def welcomed? = welcomed_at.present?

  private

  def access_reduced?
    banned = just_banned?
    demoted = saved_change_to_role? &&
              self.class.roles[role] < self.class.roles[role_before_last_save]
    banned || demoted
  end

  def just_banned?
    saved_change_to_status? && status_banned?
  end

  def evict_realtime_connections
    DisconnectAccountConnectionsJob.perform_later(account_id)
  end

  def clear_channel_presence
    PresenceBroadcastJob.perform_later(account_id, channel_id)
  end
end
