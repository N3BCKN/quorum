module MentionsHelper
  MENTION_CLASSES = "text-accent font-medium bg-accent-tint/60 rounded px-0.5".freeze

  # Renders a message body with mentions highlighted.
  #
  # `mentions` is a { downcased_global_account_name => account_id } hash for the INDIVIDUAL
  # mentions actually resolved (the durable Mention rows), so only authorized @handles light
  # up — never arbitrary @text. Each highlighted handle is a clickable <button> that opens the
  # shared profile hovercard (profile_card_controller, mounted on the messages container) for
  # the mentioned account.
  #
  # `scope` is the message's COLLECTIVE mention_scope ("room"/"channel"/nil). When present it
  # also highlights the matching literal token (@here / @everyone) — as a non-clickable span
  # (no single account behind it). An unauthorized/rejected @everyone has scope none, so it
  # renders as plain text — the visible signal that it didn't fire.
  #
  # XSS-safe: the body is HTML-escaped FIRST, then matched tokens are wrapped. account_names are
  # enforced to [a-z0-9._-] only (Account validation) so they carry no markup characters,
  # account_ids are integers, and the route is app-generated — the inserted markup never carries
  # unescaped user input.
  def highlight_mentions(body, mentions, scope: nil)
    return "" if body.blank?

    escaped = ERB::Util.html_escape(body)
    mentions = (mentions || {}).transform_keys { |k| k.to_s.downcase }

    escaped = highlight_individual(escaped, mentions) if mentions.any?
    escaped = highlight_collective(escaped, scope)

    escaped.html_safe
  end

  private

  def highlight_individual(escaped, mentions)
    # @handle followed by a non-handle char (or end) so "@bob" doesn't match inside "@bobby".
    # Case-insensitive — handles are stored lowercase, input may not be.
    pattern = /@(?:#{Regexp.union(mentions.keys).source})(?![a-z0-9._-])/i

    escaped.gsub(pattern) do |token|
      account_id = mentions[token[1..].downcase]
      next token unless account_id # matched another handle's prefix; leave as-is

      mention_button(token, account_id)
    end
  end

  def mention_button(token, account_id)
    %(<button type="button" class="#{MENTION_CLASSES} hover:underline cursor-pointer" ) +
      %(data-action="click->profile-card#open" ) +
      %(data-profile-card-url-param="#{card_account_path(account_id)}">#{token}</button>)
  end

  def highlight_collective(escaped, scope)
    token = case scope.to_s
    when "channel" then "@everyone"
    when "room" then "@here"
    end
    return escaped unless token

    pattern = /(?<![a-z0-9._-])#{Regexp.escape(token)}(?![a-z0-9._-])/i
    escaped.gsub(pattern) { |match| %(<span class="#{MENTION_CLASSES}">#{match}</span>) }
  end
end
