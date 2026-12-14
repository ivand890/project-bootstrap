#!/usr/bin/env bash
# SessionStart hook and on-demand check: reports what this machine is missing for an
# initialized project. Read-only, no network, silent when nothing is missing or the
# project was never initialized. Always exits 0.
set -uo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

command -v jq >/dev/null || exit 0
DIR="$(project_root "${1:-${CLAUDE_PROJECT_DIR:-$PWD}}")" || exit 0
profile="$(project_profile "$DIR")"
[ -n "$profile" ] || exit 0

missing=()
need_tool() { command -v "$1" >/dev/null || missing+=("tool $1"); }
need_tool git
node_deps_missing=0
while IFS= read -r line; do
  [ -n "$line" ] || continue
  eco="${line##* }"
  rel="${line% *}"
  tool="$(eco_tool "$DIR/$rel" "$eco")"
  [ -z "$tool" ] || need_tool "$tool"
  if [ "$eco" = node ] && [ ! -d "$DIR/$rel/node_modules" ] \
     && ! { [ "$tool" = yarn ] && { [ -f "$DIR/$rel/.pnp.cjs" ] || [ -f "$DIR/$rel/.pnp.mjs" ]; }; }; then
    node_deps_missing=1
  fi
done < <(project_ecosystems "$DIR")

# Tools the stack does not reveal. The file comes from the repo and this output reaches the
# agent's context, so anything that is not a plain executable name is ignored.
while IFS= read -r tool; do
  case "$tool" in
    ''|*[!A-Za-z0-9._+-]*) ;;
    *) need_tool "$tool" ;;
  esac
done < <(jq -r '(.tools // [])[] | strings' "$(project_config "$DIR")" 2>/dev/null)

INSTALLED="$HOME/.claude/plugins/installed_plugins.json"
while IFS= read -r id; do
  case "$id" in
    ''|*[!A-Za-z0-9._@-]*) continue ;;
  esac
  jq -e --arg k "$id" --arg d "$DIR" \
    '(.plugins[$k] // []) | map(select(.scope == "user" or .projectPath == $d)) | length > 0' \
    "$INSTALLED" >/dev/null 2>&1 || missing+=("plugin $id")
done < <(command -v claude >/dev/null && jq -r '(.enabledPlugins // {}) | to_entries[] | select(.value == true) | .key' "$DIR/.claude/settings.json" 2>/dev/null)

if [ "$node_deps_missing" = 1 ]; then missing+=("project dependencies not installed"); fi
if [ "$profile" = orchestrated ] && grep -qsF "$ORCH_BEGIN" "$DIR/AGENTS.md"; then
  for file in orchestration.md resolve-delegate.sh; do
    [ -s "$DIR/.agents/$file" ] || missing+=(".agents/$file")
  done
fi
if [ "$profile" = orchestrated ] && codex_present; then
  # Only what setup would fix: an explicit level, or a form setup leaves alone, is the user's.
  case "$(codex_trust_level "$DIR")" in ""|none) missing+=("Codex trust") ;; esac
fi
grep -qxF "$DIR" "$READY_FILE" 2>/dev/null || grep -qxF "$DIR" "$LEGACY_READY_FILE" 2>/dev/null || missing+=("project registration on this machine")

[ ${#missing[@]} -eq 0 ] && exit 0
printf '[init-project] This machine is not ready for %s yet. Missing:\n' "$(basename "$DIR")"
printf -- '- %s\n' "${missing[@]}"
echo 'If you are the main thread: tell the user and offer to run the init-project skill. If you are a delegated agent: ignore this notice.'
exit 0
