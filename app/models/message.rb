class Message < ApplicationRecord
  ALLOWED_IMAGE_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze
  MAX_IMAGE_BYTES = 10.megabytes

  # Typy serwowane jako oryginał, nigdy jako wariant: generowanie wariantu albo
  # spłaszcza animację (libvips, pojedyncza klatka), albo przetwarza wszystkie
  # klatki (koszt CPU/pamięci — flagowany przy slice 4). Rozmiar i tak ograniczony
  # przez MAX_IMAGE_BYTES, więc oryginał jest bezpieczny do podania inline.
  SERVE_ORIGINAL_TYPES = %w[image/gif].freeze

  def self.serve_original?(content_type)
    content_type.to_s.in?(SERVE_ORIGINAL_TYPES)
  end

  # Polymorphic: Room now, Conversation (DM) later with no migration.
  belongs_to :messageable, polymorphic: true
  belongs_to :author, class_name: "Account"

  # Display variant is preprocessed in a background job (never inline) — see
  # ProcessMessageImagesJob. The component references this same named variant.
  has_many_attached :images do |attachable|
    attachable.variant :display, resize_to_limit: [ 1600, 1600 ]
  end

  # Emoji reactions. Preloaded (with reactor accounts where needed) by the page
  # services so the reaction bar aggregates counts in memory — never COUNT(*) per
  # message (scalability).
  has_many :reactions, dependent: :destroy

  # @-mentions resolved at send time (ResolveMentions). Preloaded with :account by
  # the page services / broadcast jobs so the component can highlight handles
  # without an N+1, and read by FanOutUnreadJob to flag the mention badge.
  has_many :mentions, dependent: :destroy

  # Collective mention scope (@everyone / @here). Set by ResolveMentionScope at send
  # time AFTER authorization. Unlike individual mentions there is NO per-person row:
  # FanOutUnreadJob flags every MessageRecipients recipient when this isn't `none`,
  # and the helper highlights the matching token. `none` is the default.
  #   room    = @here     — recipients of THIS room (MessageRecipients boundary)
  #   channel = @everyone — the whole (room-visible) channel; mod/admin/owner only
  enum :mention_scope, { none: 0, room: 1, channel: 2 }, default: :none, prefix: true

  validate :body_or_images_present
  validate :images_are_images
  validate :images_within_size

  # Soft delete: keep the row (audit trail) and show a tombstone, never purge.
  scope :kept, -> { where(deleted_at: nil) }

  # Keyset pagination: strictly-older page anchored on (created_at, id).
  scope :before_cursor, ->(time, id) {
    where("(messages.created_at, messages.id) < (?, ?)", time, id)
  }

  def deleted?
    deleted_at.present?
  end

  def edited?
    edited_at.present?
  end

  # { downcased_global_account_name => account_id } for every individual mention on
  # this message, for the highlighter to turn each @handle into a clickable hovercard
  # trigger. Assumes `mentions: :account` is preloaded (page services / broadcast
  # jobs do) so this never triggers an N+1.
  def mentioned_account_map
    mentions.each_with_object({}) do |mention, map|
      name = mention.account.account_name
      map[name.downcase] = mention.account_id if name.present?
    end
  end

  def soft_delete!
    update!(deleted_at: Time.current)
  end

  private

  def body_or_images_present
    return if body.present? || images.attached?

    errors.add(:base, "Message must have text or at least one image")
  end

  def images_are_images
    return if detected_image_types.all? { |type| type.in?(ALLOWED_IMAGE_TYPES) }

    errors.add(:images, "must be an image (PNG, JPEG, GIF or WebP)")
  end

  # MIME type of each pending image detected from the file's ACTUAL bytes (magic
  # numbers) — never the client-declared content_type or filename, both of which
  # are spoofable (e.g. an SVG/HTML payload sent as image/png). For attachables
  # already stored as a blob (server-side or direct-upload signed_id) we fall
  # back to the Active-Storage-identified type, which is itself magic-first.
  def detected_image_types
    change = attachment_changes["images"]
    attachables = change ? Array(change.attachables) : []

    images.each_with_index.map do |image, i|
      magic_image_type(attachables[i]) || image.blob&.content_type.to_s
    end
  end

  def magic_image_type(attachable)
    case attachable
    when ActionDispatch::Http::UploadedFile, Rack::Test::UploadedFile
      io = attachable.open
      io.rewind
      Marcel::MimeType.for(io)
    when IO, StringIO, File, Tempfile
      attachable.rewind
      Marcel::MimeType.for(attachable)
    end
  rescue StandardError
    nil
  end

  def images_within_size
    images.each do |image|
      next if image.blob.byte_size <= MAX_IMAGE_BYTES

      errors.add(:images, "must each be 10 MB or smaller")
      break
    end
  end
end
