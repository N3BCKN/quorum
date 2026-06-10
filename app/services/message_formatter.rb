# frozen_string_literal: true

require "redcarpet"
require "rouge"
require "rouge/plugins/redcarpet"

# Renders a raw message body (Markdown source) into safe display HTML.
#
# The Message model stores the body RAW — formatting is purely a render-layer
# concern, applied here at display time (and cached upstream, see
# MentionsHelper#render_message_body).
#
# Security is the whole point of this object: Markdown from a user is an XSS
# vector, so we sanitize the OUTPUT with an allowlist rather than trusting the
# input. Three layers of defense:
#   1. Redcarpet renders with `filter_html: true` — raw HTML embedded in the
#      body is never emitted as markup (it comes out as visible text). Links are
#      `safe_links_only` (no javascript:) and get rel/target hardening.
#   2. The rendered HTML is run through Rails' allowlist sanitizer (Loofah) — a
#      backstop that strips any tag/attribute/protocol not explicitly allowed
#      (no <script>/<style>/<iframe>, no on* handlers, no javascript: hrefs).
#   3. Code (inline + fenced) is escaped — Rouge emits already-escaped, syntax-
#      highlighted <span> tokens; their `class` is the only thing allowed through.
#
# @mentions are injected LAST, walking the sanitized DOM's text nodes only and
# skipping <pre>/<code>/<a> — so `@here` inside a code block stays literal and
# mentions never land inside an attribute or an existing link. The injected
# <button> markup is app-generated (validated [a-z0-9._-] handle, router-built
# path keyed on that handle), so it is safe to add after the sanitize pass.
class MessageFormatter
  # Allowlist for the sanitize pass — Markdown's full output surface plus the
  # <span class> tokens Rouge produces for syntax highlighting.
  ALLOWED_TAGS = %w[p br strong em del code pre blockquote ul ol li a h1 h2 h3 span hr].freeze
  ALLOWED_ATTRIBUTES = %w[href class rel target].freeze

  # Tailwind classes for a highlighted mention — kept in sync with how
  # MentionsHelper renders them so room/DM/saved views look identical.
  MENTION_CLASSES = "text-accent font-medium bg-accent-tint/60 rounded px-0.5".freeze

  # Ancestor tags inside which an @handle must NOT be turned into a mention.
  MENTION_SKIP_ANCESTORS = %w[pre code a button].freeze

  class << self
    # body     — raw Markdown source (Message#body)
    # mentions — { downcased_global_account_name => account_id } for the resolved
    #            individual Mention rows (only authorized @handles light up)
    # scope    — collective mention_scope ("room"/"channel"/nil) for @here/@everyone
    def render(body, mentions: {}, scope: nil)
      return "".html_safe if body.blank?

      html = markdown.render(body)
      html = sanitize(html)
      html = inject_mentions(html, mentions, scope)
      html.html_safe
    end

    private

    # Redcarpet is not thread-safe for concurrent renders on a shared instance,
    # so memoize per-thread rather than per-class. Cheap regardless — the render
    # result is cached upstream, so this is rarely hit on a warm cache.
    def markdown
      Thread.current[:message_formatter_markdown] ||= build_markdown
    end

    def build_markdown
      renderer = HTMLWithRouge.new(
        filter_html: true,          # raw HTML in the body is escaped, not rendered
        no_styles: true,            # drop any <style>/style= entirely
        safe_links_only: true,      # no javascript:/data: links
        hard_wrap: true,            # single newlines become <br> (chat-like)
        link_attributes: { rel: "noopener nofollow ugc", target: "_blank" }
      )

      ::Redcarpet::Markdown.new(
        renderer,
        fenced_code_blocks: true,
        disable_indented_code_blocks: true,  # avoid accidental code from leading spaces
        no_intra_emphasis: true,             # so foo_bar_baz isn't italicised
        autolink: true,
        strikethrough: true,
        lax_spacing: true,
        space_after_headers: true,           # "#tag" stays text, "# heading" is a heading
        tables: false
      )
    end

    def sanitize(html)
      ActionController::Base.helpers.sanitize(
        html, tags: ALLOWED_TAGS, attributes: ALLOWED_ATTRIBUTES
      )
    end

    def inject_mentions(html, mentions, scope)
      mentions = (mentions || {}).transform_keys { |k| k.to_s.downcase }
      collective = collective_token(scope)
      return html if mentions.empty? && collective.nil?

      fragment = Nokogiri::HTML5.fragment(html)
      fragment.xpath(".//text()").each do |node|
        next if skip_node?(node)

        replaced = mark_mentions(node.content, mentions, collective)
        node.replace(Nokogiri::HTML5.fragment(replaced)) if replaced
      end
      fragment.to_html
    end

    def skip_node?(node)
      node.ancestors.any? { |a| MENTION_SKIP_ANCESTORS.include?(a.name) }
    end

    # Returns HTML with @mentions wrapped, or nil if this text held none (so the
    # caller can skip re-parsing the node). Escapes first — handles are
    # [a-z0-9._-] and @here/@everyone carry no markup chars, so escaping never
    # disturbs the tokens (same contract as MentionsHelper).
    def mark_mentions(text, mentions, collective)
      escaped = ERB::Util.html_escape(text)
      out = escaped.dup

      out = wrap_individual(out, mentions) if mentions.any?
      out = wrap_collective(out, collective) if collective

      out == escaped ? nil : out
    end

    def wrap_individual(escaped, mentions)
      # @handle followed by a non-handle char (or end) so "@bob" doesn't match
      # inside "@bobby". Case-insensitive — handles are stored lowercase.
      pattern = /@(?:#{Regexp.union(mentions.keys).source})(?![a-z0-9._-])/i
      escaped.gsub(pattern) do |token|
        handle = token[1..].downcase
        next token unless mentions.key?(handle) # matched another handle's prefix; leave as-is

        mention_button(token, handle)
      end
    end

    def wrap_collective(escaped, token)
      pattern = /(?<![a-z0-9._-])#{Regexp.escape(token)}(?![a-z0-9._-])/i
      escaped.gsub(pattern) { |match| %(<span class="#{MENTION_CLASSES}">#{match}</span>) }
    end

    def collective_token(scope)
      case scope.to_s
      when "channel" then "@everyone"
      when "room" then "@here"
      end
    end

    def mention_button(token, handle)
      # URLs address accounts by their handle, not the id; the handle is the
      # validated [a-z0-9._-] mention key, safe as a path segment.
      path = Rails.application.routes.url_helpers.card_account_path(handle)
      %(<button type="button" class="#{MENTION_CLASSES} hover:underline cursor-pointer" ) +
        %(data-action="click->profile-card#open" ) +
        %(data-profile-card-url-param="#{path}">#{token}</button>)
    end
  end

  # Redcarpet HTML renderer that routes fenced code blocks through Rouge for
  # server-side syntax highlighting. Rouge's HTML formatter emits already-escaped
  # <span class> tokens; the wrapping `.highlight` scopes the theme CSS.
  class HTMLWithRouge < ::Redcarpet::Render::HTML
    def block_code(code, language)
      lexer = ::Rouge::Lexer.find_fancy(language&.split&.first) || ::Rouge::Lexers::PlainText
      highlighted = ::Rouge::Formatters::HTML.new.format(lexer.lex(code))
      %(<pre class="highlight"><code>#{highlighted}</code></pre>)
    end
  end
end
