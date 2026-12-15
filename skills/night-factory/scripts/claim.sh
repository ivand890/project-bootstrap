#!/usr/bin/env bash
# Takes one launch of a night-factory job. The launcher gives a job a run key, and T3 may
# start the same job in a second thread when the first turn fails; only one may do the work.
# Usage: claim.sh <run key>
set -euo pipefail

KEY="${1:-}"
printf '%s' "$KEY" | grep -qE '^[A-Za-z0-9_-]{8,100}$' || { echo "Usage: claim.sh <run key>" >&2; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
CLAIMS="${XDG_STATE_HOME:-$HOME/.local/state}/night-factory/claims"
mkdir -p "$CLAIMS"
# mkdir is atomic: of two threads with the same key, one wins.
if mkdir "$CLAIMS/$KEY" 2>/dev/null; then echo "STATUS:claimed"
elif [ -d "$CLAIMS/$KEY" ]; then echo "STATUS:already_claimed"
else echo "Could not write $CLAIMS" >&2; exit 1; fi
find "$CLAIMS" -mindepth 1 -maxdepth 1 -type d -mtime +30 -exec rmdir {} + 2>/dev/null || true

# The launcher is a copy, so an update of the skill does not reach it on its own.
INSTALLED="${T3CODE_HOME:-$HOME/.t3}/workflows/night-factory"
for f in "$HERE/gate.sh" "$HERE/../workflow/launcher.ts"; do
  if [ -e "$INSTALLED" ] && ! cmp -s "$f" "$INSTALLED/$(basename "$f")"; then echo "STATUS:hint:launcher_outdated"; break; fi
done
