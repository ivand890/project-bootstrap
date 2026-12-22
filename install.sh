#!/usr/bin/env bash
# Install plain skills. Keep the original Claude-only default for existing users.
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
usage() { echo "Usage: install.sh [--target claude|codex|antigravity|all] [--link] [--force]" >&2; exit 2; }
LINK=0; FORCE=0; target=claude
while [ $# -gt 0 ]; do
  case "$1" in
    --link) LINK=1 ;;
    --force) FORCE=1 ;;
    --target) [ $# -ge 2 ] || usage; target="$2"; shift ;;
    *) usage ;;
  esac
  shift
done
command -v jq >/dev/null || echo "Warning: the skills need jq, which is not installed." >&2

targets=()
case "$target" in claude|codex|antigravity|all) ;; *) usage ;; esac
case "$target" in claude|all) targets+=("$HOME/.claude/skills") ;; esac
case "$target" in codex|all) targets+=("$HOME/.agents/skills") ;; esac
case "$target" in antigravity|all) targets+=("$HOME/.gemini/config/skills") ;; esac
skills=(init-project delegate delegate-codex night-factory refine-issue council)

# Check all destinations before changing the first one.
for dir in "${targets[@]}"; do
  for skill in "${skills[@]}"; do
    dest="$dir/$skill"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
      [ "$FORCE" = 1 ] || { echo "$dest already exists; use --force to replace it." >&2; exit 1; }
      if [ ! -L "$dest" ] && [ "$dest" -ef "$REPO/skills/$skill" ]; then
        echo "Refusing to overwrite the source at $dest" >&2; exit 1
      fi
    fi
  done
done
for dir in "${targets[@]}"; do
  mkdir -p "$dir"
  for skill in "${skills[@]}"; do
    dest="$dir/$skill"
    if [ "$FORCE" = 1 ]; then rm -rf "$dest"; fi
    if [ "$LINK" = 1 ]; then ln -s "$REPO/skills/$skill" "$dest"; else cp -R "$REPO/skills/$skill" "$dest"; fi
    echo "Installed $dest"
  done
done
