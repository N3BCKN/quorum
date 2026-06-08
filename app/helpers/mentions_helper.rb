module MentionsHelper
  MENTION_CLASSES = "text-accent font-medium bg-accent-tint/60 rounded px-0.5"

  # Renders a message body with the given @handles highlighted. `handles` is the
  # set of GLOBAL account_names actually mentioned (from the durable Mention rows),
  # so only authorized mentions light up — never arbitrary @text.
  #
  # XSS-safe: the body is HTML-escaped FIRST, then matched handles are wrapped in a
  # span. account_names are [a-z0-9._-] only, so escaping never alters them and the
  # match still lands on the original token; the final buffer is safe because every
  # byte of user input was escaped before any markup was inserted.
  def highlight_mentions(body, handles)
    return "" if body.blank?

    escaped = ERB::Util.html_escape(body)
    handles = Array(handles).map(&:to_s).reject(&:blank?)
    return escaped if handles.empty?

    # @handle followed by a non-handle char (or end) so "@bob" doesn't match inside
    # "@bobby". Case-insensitive — handles are stored lowercase, input may not be.
    pattern = /@(?:#{Regexp.union(handles).source})(?![a-z0-9._-])/i

    escaped.gsub(pattern) { |token| %(<span class="#{MENTION_CLASSES}">#{token}</span>) }.html_safe
  end
end
