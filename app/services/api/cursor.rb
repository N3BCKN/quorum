module Api
  # Opaque, stateless pagination-cursor codec shared by every list endpoint.
  #
  # A cursor is the keyset tuple of the last row on a page (e.g. [created_at, id]
  # for messages, [id] for channels), JSON-encoded then URL-safe Base64'd. Encoding
  # makes it OPAQUE on purpose: a client must treat it as a blob and never parse an
  # id out of it, so we keep the freedom to change the keyset later. The codec is
  # resource-agnostic — it round-trips an array of JSON scalars; each controller owns
  # what goes in the tuple and how to coerce the decoded values back (ISO8601 → Time,
  # String → Integer).
  module Cursor
    # Raised on any malformed cursor (bad Base64, non-array JSON, wrong arity).
    # Subclasses ArgumentError so a controller `Integer(...)`/`Time.iso8601(...)`
    # coercion failure on a decoded value can raise the same type and funnel through
    # the one rescue_from in Api::CursorPagination → a 400 "Invalid cursor.".
    class InvalidCursor < ArgumentError; end

    module_function

    # parts: Array of JSON-serializable scalars (the keyset tuple). Returns the
    # opaque, URL-safe, unpadded Base64 string.
    def encode(parts)
      Base64.urlsafe_encode64(JSON.generate(Array(parts)), padding: false)
    end

    # str: the opaque cursor. Returns the decoded Array of scalars. arity, when
    # given, asserts the tuple length so a truncated/forged cursor fails loudly here
    # rather than silently mis-paginating.
    def decode(str, arity: nil)
      json    = Base64.urlsafe_decode64(str.to_s)
      decoded = JSON.parse(json)
      raise InvalidCursor, "cursor is not an array" unless decoded.is_a?(Array)
      raise InvalidCursor, "cursor arity mismatch" if arity && decoded.length != arity

      decoded
    rescue ArgumentError => e
      # urlsafe_decode64 raises ArgumentError on malformed Base64; InvalidCursor is
      # itself an ArgumentError so re-raise it unchanged, wrap anything else.
      raise e if e.is_a?(InvalidCursor)

      raise InvalidCursor, "malformed cursor"
    rescue JSON::ParserError
      raise InvalidCursor, "malformed cursor"
    end
  end
end
