class Message < ApplicationRecord
  ALLOWED_IMAGE_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze
  MAX_IMAGE_BYTES = 10.megabytes

  # Polymorphic: Room now, Conversation (DM) later with no migration.
  belongs_to :messageable, polymorphic: true
  belongs_to :author, class_name: "Account"

  # Display variant is preprocessed in a background job (never inline) — see
  # ProcessMessageImagesJob. The component references this same named variant.
  has_many_attached :images do |attachable|
    attachable.variant :display, resize_to_limit: [ 1600, 1600 ]
  end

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

  def soft_delete!
    update!(deleted_at: Time.current)
  end

  private

  def body_or_images_present
    return if body.present? || images.attached?

    errors.add(:base, "Message must have text or at least one image")
  end

  def images_are_images
    images.each do |image|
      next if image.blob.content_type.in?(ALLOWED_IMAGE_TYPES)

      errors.add(:images, "must be an image (PNG, JPEG, GIF or WebP)")
      break
    end
  end

  def images_within_size
    images.each do |image|
      next if image.blob.byte_size <= MAX_IMAGE_BYTES

      errors.add(:images, "must each be 10 MB or smaller")
      break
    end
  end
end
