module Api
  # Shared keyset-pagination glue for every list endpoint, so the `{data, next_cursor}`
  # envelope, the limit clamp and the opaque-cursor handling live in ONE place. Included
  # in Api::V1::BaseController.
  #
  # The contract (uniform across the API):
  #   request:  ?cursor=<opaque>&limit=<n>   (limit default 50, hard max 200)
  #   response: { "data": [...], "next_cursor": "<opaque>"|null }
  #
  # A controller owns its query (the keyset WHERE + ORDER + the N+1 fetch), because
  # only it knows the keyset columns; this concern owns the cross-cutting plumbing.
  module CursorPagination
    extend ActiveSupport::Concern

    DEFAULT_LIMIT = 50
    MAX_LIMIT     = 200

    included do
      # A malformed/forged cursor (bad Base64, wrong arity, or a value that fails the
      # controller's Integer()/Time.iso8601() coercion) is an honest client error, not
      # an enumeration oracle — it never depends on whether a resource exists. Surface
      # it as 400, alongside handle_parameter_missing.
      rescue_from Api::Cursor::InvalidCursor, with: :handle_invalid_cursor
    end

    private

    # Clamp the client-supplied page size into [1, MAX_LIMIT]; default when absent.
    # A hard ceiling is mandatory: bots loop, and an unbounded limit would let one
    # request scan a high-volume table.
    def page_limit
      raw = params[:limit].presence&.to_i || DEFAULT_LIMIT
      raw.clamp(1, MAX_LIMIT)
    end

    # Decoded keyset tuple (Array) or nil when no cursor was sent. Raises
    # Api::Cursor::InvalidCursor (→ 400) on a malformed cursor. `arity` asserts the
    # expected tuple length.
    def decoded_cursor(arity: nil)
      raw = params[:cursor].presence
      return nil unless raw

      Api::Cursor.decode(raw, arity: arity)
    end

    # Render the uniform list envelope. `records` is the page already trimmed to
    # page_limit; `next_page` says whether a further page exists (the controller
    # detects this by fetching page_limit + 1 rows). serialize_with maps a record →
    # Hash; cursor_for maps the LAST record → the keyset tuple to encode.
    def render_page(records, next_page:, serialize_with:, cursor_for:)
      next_cursor = next_page && records.any? ? Api::Cursor.encode(cursor_for.call(records.last)) : nil

      render json: {
        data: records.map { |record| serialize_with.call(record) },
        next_cursor: next_cursor
      }
    end

    def handle_invalid_cursor(_error)
      render_api_error(code: "bad_request", status: :bad_request, message: "Invalid cursor.")
    end
  end
end
