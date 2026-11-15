#!/usr/bin/env bash
# Records the Codex model for delegated tasks in .claude/init-project.json, where the
# delegate-codex skill reads it. Other keys in the file are kept.
# Usage: set-codex-model.sh <dir> <model>
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
USAGE="Usage: set-codex-model.sh <dir> <model>"
DIR="$(cd "${1:?$USAGE}" && pwd -P)"
MODEL="${2:?$USAGE}"
# The id ends up in prompts and tool calls, so accept only what a model id looks like.
case "$MODEL" in *[!A-Za-z0-9._:/-]*) echo "Not a model id: $MODEL" >&2; exit 2 ;; esac
FILE="$DIR/.claude/init-project.json"
current='{}'
if [ -s "$FILE" ]; then
  current="$(jq -c 'if type == "object" then . else error("not an object") end' "$FILE" 2>/dev/null)" \
    || { echo "$FILE is not a JSON object; not touching it" >&2; exit 2; }
fi
if [ "$(jq -r '.codexModel // ""' <<< "$current")" = "$MODEL" ]; then
  echo "  ok Codex model already $MODEL"; exit 0
fi
mkdir -p "$DIR/.claude"
jq --indent 2 --arg m "$MODEL" '.codexModel = $m' <<< "$current" | atomic_write "$FILE"
echo "  -> recorded Codex model $MODEL in .claude/init-project.json"
