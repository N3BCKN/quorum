module MentionsHelper
  # Renders a message body as safe display HTML: Markdown formatting (bold,
  # italics, lists, blockquotes, inline + fenced code with syntax highlighting,
  # links) with @mentions highlighted. The actual rendering + sanitization lives
  # in MessageFormatter — this helper only wraps it in a fragment cache.
  #
  # `mentions` is a { downcased_global_account_name => account_id } hash for the
  # INDIVIDUAL mentions actually resolved (the durable Mention rows), so only
  # authorized @handles light up. `scope` is the COLLECTIVE mention_scope
  # ("room"/"channel"/nil) for @here / @everyone.
  #
  # Caching (scalability): Markdown + Rouge + DOM mention injection is expensive
  # to run per message on a hot timeline, so we cache the rendered HTML in
  # Rails.cache (Redis) keyed on the record + updated_at — an edit bumps
  # updated_at and busts it. Works on the broadcast path too (render once, then
  # serve from cache to every subscriber). The body itself stays raw in the DB.
  def render_message_body(message, mentions, scope: nil)
    return "".html_safe if message.body.blank?

    mention_ids = (mentions || {}).values.compact.sort
    # The "v2" version token busts cached HTML from before mention cards were keyed
    # on the account handle (old entries held /accounts/<id>/card, which now 404).
    cache_key = [ "message-html-v2", message.id, message.updated_at.to_i, scope, mention_ids ]

    html = Rails.cache.fetch(cache_key) do
      MessageFormatter.render(message.body, mentions: mentions, scope: scope)
    end
    html.html_safe
  end
end
