class Message < ApplicationRecord
  ALLOWED_IMAGE_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze
  MAX_IMAGE_BYTES = 10.megabytes

  # Media-container families MediaRecorder emits across browsers (Chrome/Firefox →
  # webm/opus, Safari → mp4/aac, plus ogg/mp3). Marcel keys off the container magic,
  # so the SAME audio track surfaces under several MIME spellings — a webm container
  # reads as video/webm or application/x-matroska, ogg as application/ogg, an mp4
  # audio file as video/mp4. We therefore allow the whole container family; this is a
  # first-line filter that rejects non-media payloads (images, SVG, PDF, scripts).
  # The AUTHORITATIVE "is this really audio" check is ffprobe in TranscodeVoiceNoteJob
  # (no audio stream → :failed), which also strips any video track (-vn). Validation
  # is on the ACTUAL bytes (magic), never the client-declared content_type/filename.
  ALLOWED_VOICE_UPLOAD_TYPES = %w[
    audio/webm video/webm audio/x-matroska video/x-matroska application/x-matroska
    audio/ogg video/ogg application/ogg
    audio/mp4 video/mp4 audio/mpeg audio/aac audio/x-m4a
  ].freeze
  # Hard size bound at save time (opus ~2 min ≈ <1 MB, but raw containers vary —
  # never trust the client). Duration is bounded separately by the transcode job.
  MAX_VOICE_UPLOAD_BYTES = 10.megabytes

  # Office documents — a SEPARATE attachment family from images (no variant
  # pipeline, served download-only, never rendered inline). Validated on the
  # ACTUAL bytes (magic), same discipline as images/voice. The allowlist is
  # POSITIVE, so HTML/SVG/JS payloads (the XSS vectors) are rejected outright.
  # .docx/.xlsx/.pptx are OOXML = ZIP containers, so pure magic reports
  # application/zip; see #detected_document_types for how those resolve safely.
  ALLOWED_DOCUMENT_TYPES = %w[
    application/pdf
    text/plain
    text/csv
    application/vnd.openxmlformats-officedocument.wordprocessingml.document
    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
    application/vnd.openxmlformats-officedocument.presentationml.presentation
  ].freeze
  OOXML_EXTENSIONS = %w[.docx .xlsx .pptx].freeze
  # Documents run larger than images (PDFs, decks) but stay bounded — never trust
  # the client. Images keep their own tighter 10 MB cap.
  MAX_DOCUMENT_BYTES = 25.megabytes
  # Bound the attachment fan-out per message: at 25 MB each, an unbounded count is
  # a storage/memory DoS lever (the download path streams each file). 10 documents
  # per message is generous for office work.
  MAX_DOCUMENTS_PER_MESSAGE = 10

  # Typy serwowane jako oryginał, nigdy jako wariant: generowanie wariantu albo
  # spłaszcza animację (libvips, pojedyncza klatka), albo przetwarza wszystkie
  # klatki (koszt CPU/pamięci — flagowany przy slice 4). Rozmiar i tak ograniczony
  # przez MAX_IMAGE_BYTES, więc oryginał jest bezpieczny do podania inline.
  SERVE_ORIGINAL_TYPES = %w[image/gif].freeze

  def self.serve_original?(content_type)
    content_type.to_s.in?(SERVE_ORIGINAL_TYPES)
  end

  # Coarse document family for the file-card icon/label in the message components.
  # Keyed off the stored (magic-validated) content_type — keeps the branching out
  # of the templates. Falls back to :file for anything unrecognized.
  def self.document_kind(content_type)
    case content_type.to_s
    when "application/pdf" then :pdf
    when "application/vnd.openxmlformats-officedocument.wordprocessingml.document" then :word
    when "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" then :excel
    when "application/vnd.openxmlformats-officedocument.presentationml.presentation" then :powerpoint
    when "text/csv" then :csv
    when "text/plain" then :text
    else :file
    end
  end

  # Short uppercase type tag for the file-card icon (PDF / DOC / XLS …). Derived from
  # #document_kind so the mapping lives in one place — shared by the message document
  # cards and the Files & resources library tiles (keeps it out of the templates).
  def self.document_badge(content_type)
    case document_kind(content_type)
    when :pdf then "PDF"
    when :word then "DOC"
    when :excel then "XLS"
    when :powerpoint then "PPT"
    when :csv then "CSV"
    when :text then "TXT"
    else "FILE"
    end
  end

  # Polymorphic: Room now, Conversation (DM) later with no migration.
  belongs_to :messageable, polymorphic: true
  belongs_to :author, class_name: "Account"

  # Threads (THREADS-1) — FLAT, single-level. A reply is an ordinary Message whose
  # parent_message points at its ROOT (NULL = a root/main-stream message). Replies live
  # in the SAME messageable (Room) as their root. replies_count / last_reply_at are
  # denormalized counters on the root, maintained in CreateRoomMessage (never COUNT(*)).
  # The reply set is bounded by validation to ONE level deep — no nesting.
  belongs_to :parent_message, class_name: "Message", optional: true
  has_many :replies, class_name: "Message", foreign_key: :parent_message_id,
                     inverse_of: :parent_message, dependent: :restrict_with_exception

  # Display variant is preprocessed in a background job (never inline) — see
  # ProcessMessageImagesJob. The component references this same named variant.
  has_many_attached :images do |attachable|
    attachable.variant :display, resize_to_limit: [ 1600, 1600 ]
  end

  # A single voice note per message. The raw browser recording is transcoded to a
  # normalized MP3 by TranscodeVoiceNoteJob (off the request path) and re-attached
  # in place — we always serve the normalized file. No Active Storage variant: audio
  # isn't resized. Served through MessageVoiceNotesController (authorizing), not a
  # bearer URL, exactly like images.
  has_one_attached :voice_note

  # Office-document attachments (PDF, txt, csv, docx, xlsx, pptx). Deliberately a
  # separate family from :images — no variant block (never resized/previewed) and
  # served download-only through MessageDocumentsController (authorizing, forced
  # attachment disposition), never inline.
  has_many_attached :documents

  # Emoji reactions. Preloaded (with reactor accounts where needed) by the page
  # services so the reaction bar aggregates counts in memory — never COUNT(*) per
  # message (scalability).
  has_many :reactions, dependent: :destroy

  # @-mentions resolved at send time (ResolveMentions). Preloaded with :account by
  # the page services / broadcast jobs so the component can highlight handles
  # without an N+1, and read by FanOutUnreadJob to flag the mention badge.
  has_many :mentions, dependent: :destroy

  # SHARED pin (moderation): at most one per message. Presence drives the row's pin
  # indicator and the room/conversation "Pinned" panel.
  has_one :pin, class_name: "PinnedMessage", dependent: :destroy

  # PRIVATE per-account bookmarks of this message.
  has_many :saved_messages, dependent: :destroy

  # Collective mention scope (@everyone / @here). Set by ResolveMentionScope at send
  # time AFTER authorization. Unlike individual mentions there is NO per-person row:
  # FanOutUnreadJob flags every MessageRecipients recipient when this isn't `none`,
  # and the helper highlights the matching token. `none` is the default.
  #   room    = @here     — recipients of THIS room (MessageRecipients boundary)
  #   channel = @everyone — the whole (room-visible) channel; mod/admin/owner only
  enum :mention_scope, { none: 0, room: 1, channel: 2 }, default: :none, prefix: true

  # Voice-note lifecycle (NULL = no voice note). Set to :pending at send time, then
  # flipped by TranscodeVoiceNoteJob: :ready (playable MP3 + duration) or :failed
  # (no audio stream / over the length cap / transcode error). Drives the player UI.
  enum :voice_note_status, { pending: 0, ready: 1, failed: 2 }, prefix: :voice_note

  validate :body_or_attachment_present
  validate :images_are_images
  validate :images_within_size
  validate :voice_note_is_audio
  validate :voice_note_within_size
  validate :documents_are_allowed
  validate :documents_within_size
  validate :documents_count_within_limit
  validate :thread_reply_is_single_level, if: -> { parent_message_id.present? }
  validate :thread_reply_in_same_messageable, if: -> { parent_message_id.present? }
  validate :thread_reply_parent_not_deleted, if: -> { parent_message_id.present? }

  # Soft delete: keep the row (audit trail) and show a tombstone, never purge.
  scope :kept, -> { where(deleted_at: nil) }

  # Keyset pagination: strictly-older page anchored on (created_at, id).
  scope :before_cursor, ->(time, id) {
    where("(messages.created_at, messages.id) < (?, ?)", time, id)
  }

  # Symmetric forward keyset — used to detect that newer messages exist past an
  # anchor (the "Jump to latest" affordance when deep-linking into history); not a
  # forward-pagination path. Hits the same (..., created_at, id) composite index.
  scope :after_cursor, ->(time, id) {
    where("(messages.created_at, messages.id) > (?, ?)", time, id)
  }

  # The set of messages an Account is allowed to READ — the access boundary for
  # search, reproducing MessageRecipients/RoomPolicy#show? in one SQL round-trip
  # (subqueries, not a Ruby id list). This is a SECURITY primitive: search must
  # never surface a message — or its existence — outside this scope.
  #   Room messages: an ACTIVE (non-banned) membership in the room's channel whose
  #     rank clears the room's min_role gate (nil min_role = open to all members).
  #   Conversation messages: the account is a participant of the conversation.
  # NOTE: unlike MessageRecipients (a fan-out boundary that excludes the author),
  # search INCLUDES the searcher's own messages — visibility, not notification.
  # status/role/min_role are integer enum columns with identical mappings
  # (member:0, moderator:1, admin:2; active:0), so the raw integer compares match
  # the Ruby `Membership.roles[..] >= Room.min_roles[..]` semantics exactly.
  scope :searchable_by, ->(account) {
    where(<<~SQL.squish, account_id: account.id)
      (messages.messageable_type = 'Room' AND messages.messageable_id IN (
        SELECT rooms.id FROM rooms
        JOIN memberships ON memberships.channel_id = rooms.channel_id
        WHERE memberships.account_id = :account_id
          AND memberships.status = 0
          AND (rooms.min_role IS NULL OR memberships.role >= rooms.min_role)))
      OR
      (messages.messageable_type = 'Conversation' AND messages.messageable_id IN (
        SELECT conversation_participants.conversation_id FROM conversation_participants
        WHERE conversation_participants.account_id = :account_id))
    SQL
  }

  # SHARED pin state (viewer-agnostic) — drives the row indicator + "Pinned" panel.
  # Single record, so this is a cheap lookup when not preloaded (broadcast jobs).
  def pinned?
    pin.present?
  end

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

  # Single-level enforcement: you may reply to a ROOT message, never to a reply. The
  # parent must itself be a root (parent_message_id IS NULL). This is the server-side
  # guard that prevents accidental nesting (the UI offers no reply-to-reply affordance,
  # but the API/any path must not be able to build a tree).
  def thread_reply_is_single_level
    return if parent_message.nil?
    return if parent_message.parent_message_id.nil?

    errors.add(:parent_message_id, "cannot reply to a reply (threads are one level deep)")
  end

  # A reply inherits its root's context: it lives in the SAME messageable (Room). Guards
  # against pointing a reply at a root in another room (or a DM).
  def thread_reply_in_same_messageable
    return if parent_message.nil?
    return if parent_message.messageable_type == messageable_type &&
              parent_message.messageable_id == messageable_id

    errors.add(:parent_message_id, "must be in the same room as the message it replies to")
  end

  # Cannot reply to a tombstone — the root soft-delete keeps existing replies readable
  # (audit trail) but freezes the thread to new replies (THREADS-1 product decision).
  def thread_reply_parent_not_deleted
    return if parent_message.nil?
    return if parent_message.deleted_at.nil?

    errors.add(:parent_message_id, "cannot reply to a deleted message")
  end

  def body_or_attachment_present
    return if body.present? || images.attached? || voice_note.attached? || documents.attached?

    errors.add(:base, "Message must have text, an image, a document, or a voice note")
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
      magic_type(attachables[i]) || image.blob&.content_type.to_s
    end
  end

  def images_within_size
    images.each do |image|
      next if image.blob.byte_size <= MAX_IMAGE_BYTES

      errors.add(:images, "must each be 10 MB or smaller")
      break
    end
  end

  # Same magic-byte discipline as images: validate the pending voice note against
  # its ACTUAL bytes, not the client-declared content_type. Anything that isn't an
  # allowed audio/video container (e.g. an SVG/exe sent as audio/webm) is rejected.
  def voice_note_is_audio
    return unless voice_note.attached?

    change = attachment_changes["voice_note"]
    detected = magic_type(change&.attachable) || voice_note.blob&.content_type.to_s
    return if detected.in?(ALLOWED_VOICE_UPLOAD_TYPES)

    errors.add(:voice_note, "must be an audio recording")
  end

  def voice_note_within_size
    return unless voice_note.attached?
    return if voice_note.blob.byte_size <= MAX_VOICE_UPLOAD_BYTES

    errors.add(:voice_note, "must be 10 MB or smaller")
  end

  def documents_are_allowed
    return if detected_document_types.all? { |type| type.in?(ALLOWED_DOCUMENT_TYPES) }

    errors.add(:documents, "must be a PDF, text, CSV, Word, Excel, or PowerPoint file")
  end

  # MIME type of each pending document from its ACTUAL bytes (magic), never the
  # client-declared content_type/filename. OOXML files (.docx/.xlsx/.pptx) are ZIP
  # containers, so pure magic reports application/zip — we re-resolve those WITH
  # the filename, but ONLY when the bytes are genuinely a zip AND the name carries
  # an office extension. An HTML/script file renamed .docx reads as text/html from
  # magic, never upgrades, and fails the positive allowlist.
  def detected_document_types
    change = attachment_changes["documents"]
    attachables = change ? Array(change.attachables) : []

    documents.each_with_index.map do |doc, i|
      attachable = attachables[i]
      magic = magic_type(attachable) || doc.blob&.content_type.to_s
      next magic unless magic == "application/zip"

      name = document_filename(attachable, doc)
      next magic unless File.extname(name.to_s).downcase.in?(OOXML_EXTENSIONS)

      Marcel::MimeType.for(declared_type: "application/zip", name: name)
    end
  end

  # Filename of a pending document attachable (or the stored blob) — used only to
  # disambiguate a genuine zip into its specific OOXML type, never to grant access.
  def document_filename(attachable, doc)
    case attachable
    when ActionDispatch::Http::UploadedFile, Rack::Test::UploadedFile
      attachable.original_filename
    else
      doc.blob&.filename.to_s
    end
  end

  def documents_within_size
    documents.each do |doc|
      next if doc.blob.byte_size <= MAX_DOCUMENT_BYTES

      errors.add(:documents, "must each be 25 MB or smaller")
      break
    end
  end

  def documents_count_within_limit
    return if documents.size <= MAX_DOCUMENTS_PER_MESSAGE

    errors.add(:documents, "are limited to #{MAX_DOCUMENTS_PER_MESSAGE} per message")
  end

  # MIME type from an attachable's ACTUAL bytes (magic numbers), shared by the image
  # and voice-note validations. Returns nil for an already-stored blob (no pending
  # change) so callers fall back to the Active-Storage-identified type (magic-first).
  def magic_type(attachable)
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
end
