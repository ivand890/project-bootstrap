#!/usr/bin/env bash
# Brings initialized projects to the current template and permissions. Installs nothing,
# commits nothing and only touches projects carrying the managed block. Candidates come
# from the ready list and ~/.codex/config.toml. Always exits 0 so it cannot break a skill load.
# Usage: update-all.sh [--dry-run] [--auto]
# --auto: mode used when the skill loads. Does nothing unless the user opted in with
#         {"autoUpdate": true} in the config file: editing other repositories is their call.
set -uo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
SCRIPTS_DIR="$SKILL_DIR/scripts"

DRY=""; AUTO=0
for arg in "$@"; do
  case "$arg" in --dry-run) DRY="--dry-run" ;; --auto) AUTO=1 ;; esac
done

command -v jq >/dev/null || { echo "CONFIG assumeYes=false"; echo "Update skipped: jq is missing."; exit 0; }
echo "CONFIG assumeYes=$(config_get assumeYes false)"
if [ "$AUTO" = 1 ] && [ "$(config_get autoUpdate false)" != true ]; then
  echo "Auto-update is off."
  exit 0
fi

LOCK="$CONFIG_DIR/update.lock"
if ! mkdir -p "$CONFIG_DIR" 2>/dev/null; then
  echo "Update skipped: could not create lock directory ($CONFIG_DIR)."
  exit 0
fi
find "$LOCK" -maxdepth 0 -mmin +5 -exec rmdir {} \; 2>/dev/null
if ! mkdir "$LOCK" 2>/dev/null; then
  if [ -d "$LOCK" ]; then
    echo "Update skipped: another session is running it."
  else
    echo "Update skipped: could not create lock ($LOCK)."
  fi
  exit 0
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

changed=(); current=(); postponed=(); blocked=(); failed=(); unmarked=(); hints=()
patch='{}'

candidates() {
  cat "$READY_FILE" "$LEGACY_READY_FILE" 2>/dev/null
  # Double-quoted keys are TOML-escaped; literal ones are not.
  sed -n -e "s/^\[projects\.\"\(.*\)\"\][[:space:]]*\(#.*\)\{0,1\}\$/\1/p" "$CODEX_CFG" 2>/dev/null | sed -e 's/\\"/"/g' -e 's/\\\\/\\/g'
  sed -n -e "s/^\[projects\.'\(.*\)'\][[:space:]]*\(#.*\)\{0,1\}\$/\1/p" "$CODEX_CFG" 2>/dev/null
}

while IFS= read -r root; do
  [ -d "$root" ] || continue
  # Main checkouts only: worktrees inherit from their repository.
  [ -f "$root/.git" ] && continue
  case "$root" in "$HOME"/.t3/*) continue ;; esac
  name="$(basename "$root")"

  if [ -z "$(project_profile "$root")" ]; then
    if grep -qE "$UNMARKED_HEADING" "$root/CLAUDE.md" "$root/AGENTS.md" 2>/dev/null; then unmarked+=("$name"); fi
    continue
  fi

  # T3 does not depend on the repo state: a postponed project still gets its scripts.
  patch="$(jq -c --arg r "$root" --argjson s "$(bash "$SCRIPTS_DIR/project-scripts.sh" "$root" 2>/dev/null || echo '[]')" '. + {($r): $s}' <<< "$patch")"

  # shellcheck disable=SC2086
  if ! out="$(bash "$SCRIPTS_DIR/setup.sh" "$root" --update $DRY 2>&1)"; then
    failed+=("$name ($(tail -n 1 <<< "$out" | cut -c1-80))"); continue
  fi
  status="$(grep '^STATUS:' <<< "$out")"
  while IFS= read -r hint; do
    [ -n "$hint" ] && hints+=("$name: ${hint#STATUS:hint:}")
  done < <(grep '^STATUS:hint:' <<< "$status")
  if grep -q '^STATUS:postponed:' <<< "$status"; then
    postponed+=("$name ($(sed -n 's/^STATUS:postponed://p' <<< "$status"))")
  elif grep -q '^STATUS:unmarked' <<< "$status"; then
    unmarked+=("$name")
  elif grep -q '^STATUS:blocked:' <<< "$status"; then
    blocked+=("$name ($(sed -n 's/^STATUS:blocked://p' <<< "$status"))")
  elif grep -q '^STATUS:changed:' <<< "$status"; then
    changed+=("$name ($(sed -n 's/^STATUS:changed://p' <<< "$status" | paste -sd ',' -))")
  else
    current+=("$name")
  fi
done < <(candidates | sort -u)

line() { local label="$1"; shift; [ $# -gt 0 ] && { local IFS=';'; printf -- '- %s: %s\n' "$label" "$*" | sed 's/;/; /g'; }; }
echo "Initialized projects reviewed${DRY:+ (simulation)}:"
line "Updated" ${changed[@]+"${changed[@]}"}
line "Up to date" ${current[@]+"${current[@]}"}
line "Postponed" ${postponed[@]+"${postponed[@]}"}
line "Not touched" ${blocked[@]+"${blocked[@]}"}
line "Section without markers, not touched" ${unmarked[@]+"${unmarked[@]}"}
line "Failed" ${failed[@]+"${failed[@]}"}
line "Plugin suggestions" ${hints[@]+"${hints[@]}"}
echo "T3_PATCH_JSON=$patch"
exit 0
