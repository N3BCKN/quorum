#!/usr/bin/env bash
# PostToolUse: auto-correct style on the .rb file Claude just edited.
# Non-blocking by design (always exits 0); rubocop -A fixes what it can.
set -euo pipefail

INPUT=$(cat)
FILE=$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // empty')

[ -z "$FILE" ] && exit 0

case "$FILE" in
  *.rb)
    if command -v bundle >/dev/null 2>&1; then
      bundle exec rubocop -A "$FILE" >/dev/null 2>&1 || true
    fi
    ;;
esac

exit 0
