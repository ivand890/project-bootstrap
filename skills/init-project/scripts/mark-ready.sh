#!/usr/bin/env bash
# Records the project as ready on this machine. Given T3 scripts on stdin and no t3.json in
# the repo, creates it so they travel with the repo: T3 stores scripts per machine.
# Usage: mark-ready.sh <dir> [<<< '<scripts JSON>'], or </dev/null to skip t3.json.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
DIR="$(cd "${1:?Usage: mark-ready.sh <dir>}" && pwd -P)"
mkdir -p "$(dirname "$READY_FILE")"
grep -qxF "$DIR" "$READY_FILE" 2>/dev/null || printf '%s\n' "$DIR" >> "$READY_FILE"

[ -t 0 ] && exit 0
scripts="$(cat)"
[ -n "$scripts" ] && [ ! -f "$DIR/t3.json" ] || exit 0
jq -e 'length > 0' <<< "$scripts" >/dev/null || exit 0
jq --indent 2 '{"$schema": "https://t3.codes/schema/t3.json", scripts: map(del(.id))}' <<< "$scripts" > "$DIR/t3.json"
echo "  -> created t3.json with the project scripts"
