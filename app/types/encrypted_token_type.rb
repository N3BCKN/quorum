# Transparently encrypts a string column at rest (AES-256-GCM) using a key
# derived from the app's secret_key_base. Used for Invitation#shareable_token so
# a raw DB/backup read never yields a live, redeemable invite link — the value is
# only ever decrypted in-process when the panel re-displays the link.
#
# We use this instead of `encrypts` because Active Record Encryption needs its own
# managed keys (credentials), whereas this reuses the existing secret_key_base and
# needs no extra key plumbing. The column is never queried by value (lookup is
# always by token_digest), so non-deterministic per-write IVs are fine.
class EncryptedTokenType < ActiveRecord::Type::String
  # DB -> Ruby (on load).
  def deserialize(value)
    return if value.nil?

    encryptor.decrypt_and_verify(value)
  rescue ActiveSupport::MessageEncryptor::InvalidMessage
    nil
  end

  # Ruby -> DB (on save).
  def serialize(value)
    return if value.nil?

    encryptor.encrypt_and_sign(value.to_s)
  end

  private

  def encryptor
    key = Rails.application.key_generator.generate_key("invitation shareable token", 32)
    ActiveSupport::MessageEncryptor.new(key)
  end
end
