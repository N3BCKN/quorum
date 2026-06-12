# Transparently encrypts a string column at rest (AES-256-GCM) using a key derived
# from the app's secret_key_base. Used for Account#totp_secret so a raw DB/backup
# read never yields a usable 2FA shared secret — the value is only ever decrypted
# in-process when generating/verifying a code.
#
# Same approach as EncryptedTokenType (we use this rather than Active Record
# `encrypts`, which needs its own managed keys in credentials). The key-derivation
# LABEL is DISTINCT from EncryptedTokenType's so the TOTP secret and invitation
# tokens never share a derived key. The column is never queried by value, so
# non-deterministic per-write IVs are fine.
class EncryptedSecretType < ActiveRecord::Type::String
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
    key = Rails.application.key_generator.generate_key("account totp secret", 32)
    ActiveSupport::MessageEncryptor.new(key)
  end
end
