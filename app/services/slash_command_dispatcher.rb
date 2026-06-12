# Built-in slash commands — the send-time interception at the FRONT of the message
# creation pipeline. Every create entry point (room composer, DM composer, JSON API)
# calls .call BEFORE building/authorizing a Message, so a recognized command is
# enforced SERVER-SIDE and behaves identically across the UI and the API.
#
# Scope is deliberately CLOSED: a finite set of built-in commands defined right here.
# This is NOT an extensible registry — there are no external commands, webhooks, or
# integration hooks (that would be a separate, much larger surface).
#
# Two command families:
#   CONTENT (/shrug, /me) — produce a normal, channel-visible Message. The caller
#     builds the message with the returned (transformed) body + action flag and runs
#     it through the SAME pipeline as any message: post_policy, sanitization,
#     broadcast, unread. (e.g. /me in a locked room is rejected exactly like a post.)
#   ACTION (/away, /active, /dnd) — change ONLY the sender's OWN presence, create NO
#     message, and return a silent notice shown only to the sender (never broadcast).
#
# Security: an action command mutates only the `account` passed in (the actor) — the
# signature gives it no handle on any other account. The `action` flag it returns is
# set server-side by the caller and is never in a permit-list (no mass assignment).
module SlashCommandDispatcher
  module_function

  # Markdown SOURCE for the kaomoji: the backslash + underscores are escaped so
  # Redcarpet renders the literal ¯\_(ツ)_/¯ instead of consuming the backslash or
  # italicising "(ツ)". Verified against MessageFormatter (see the spec).
  SHRUG = "¯\\\\\\_(ツ)\\_/¯"

  # The closed command set. Order is the autocomplete display order; `description`
  # feeds the autocomplete rows. Aliases (e.g. /back) are handled in #dispatch but
  # not advertised here. This array is the SINGLE source of truth — both this
  # dispatcher and the autocomplete endpoint read it.
  COMMANDS = [
    { name: "shrug",  description: "Append ¯\\_(ツ)_/¯ to your message" },
    { name: "me",     description: "Display an action, e.g. * you wave" },
    { name: "away",   description: "Set yourself to away" },
    { name: "active", description: "Set yourself back to active" },
    { name: "dnd",    description: "Set yourself to do not disturb" }
  ].freeze

  KNOWN = COMMANDS.map { |c| c[:name] }.freeze

  # The four outcomes a create controller branches on. `kind` is always present;
  # the other fields are populated per kind (see the constructors below).
  Result = Struct.new(:kind, :body, :action, :notice, :error, keyword_init: true)

  # A command word is a leading "/" + a command-like token that ENDS the token
  # (followed by whitespace or end-of-string). This keeps "/path/to/file" and URLs
  # out — there the slash is followed by more path, not a bare command — so they post
  # as ordinary text; only a real-looking "/word" is treated as a command attempt.
  COMMAND_RE = %r{\A/([a-z][a-z0-9_-]*)(?:\s|\z)}

  # body:    the raw composer/API body (may be nil).
  # account: the SENDER (current_account) — the only account an action command can touch.
  def call(body:, account:)
    stripped = body.to_s.lstrip
    match = stripped.match(COMMAND_RE)
    return passthrough unless match

    name = match[1]
    arg  = stripped.sub(%r{\A/[a-z][a-z0-9_-]*}, "").strip

    dispatch(name, arg, account)
  end

  # ---- dispatch -----------------------------------------------------------------

  def dispatch(name, arg, account)
    case name
    when "shrug"          then content(body: shrug_body(arg), action: false)
    when "me"             then me(arg)
    when "away"           then set_status(account, :away, "You're now away")
    when "active", "back" then set_status(account, :online, "You're now active")
    when "dnd"            then set_status(account, :dnd, "Do not disturb is on")
    else error("Unknown command: /#{name}")
    end
  end

  def me(arg)
    return error("Usage: /me <action>") if arg.blank?

    content(body: arg, action: true)
  end

  def shrug_body(arg)
    arg.present? ? "#{arg} #{SHRUG}" : SHRUG
  end

  # Mutates ONLY the actor account, then fans the new effective status out to the
  # account's channel presence streams — reusing the exact path the settings page
  # uses (Settings::ProfilesController#update). Broadcast unconditionally: a command
  # is an explicit set, and the broadcast is idempotent.
  def set_status(account, status, notice)
    account.update!(status: status)
    PresenceBroadcastJob.perform_later(account.id)
    handled(notice)
  end

  # ---- result constructors ------------------------------------------------------

  def passthrough            = Result.new(kind: :passthrough)
  def content(body:, action:) = Result.new(kind: :content, body: body, action: action)
  def handled(notice)        = Result.new(kind: :handled, notice: notice)
  def error(message)         = Result.new(kind: :error, error: message)
end
