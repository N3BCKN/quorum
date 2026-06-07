#!/usr/bin/env bash
# PreToolUse gate: hard-block edits to generated or secret files.
# Exit 2 blocks the tool call; exit 0 allows it.
set -euo pipefail

INPUT=$(cat)
FILE=$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // empty')

[ -z "$FILE" ] && exit 0

case "$FILE" in
  */db/schema.rb|db/schema.rb)
    echo "Blocked: db/schema.rb is generated. Create a migration instead (bin/rails g migration ...)." >&2
    exit 2
    ;;
  */config/master.key|config/master.key|*/config/credentials*|config/credentials*|*.env|*/.env|*/.env.*)
    echo "Blocked: secrets/credentials must not be edited by the agent." >&2
    exit 2
    ;;
esac

exit 0
