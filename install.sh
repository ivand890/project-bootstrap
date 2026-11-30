#!/usr/bin/env bash
# Installs the skills into ~/.claude/skills, for those who prefer them over the plugin.
# Usage: install.sh [--link] [--force]
# --link: symlink instead of copying, so a git pull updates them.
# --force: replace skills that already exist.
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
TARGET="$HOME/.claude/skills"
LINK=0; FORCE=0
for arg in "$@"; do
  case "$arg" in
    --link) LINK=1 ;;
    --force) FORCE=1 ;;
    *) echo "Usage: install.sh [--link] [--force]" >&2; exit 2 ;;
  esac
done
command -v jq >/dev/null || echo "Warning: the skills need jq, which is not installed." >&2

mkdir -p "$TARGET"
for skill in init-project delegate delegate-codex night-factory refine-issue council; do
  dest="$TARGET/$skill"
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    [ "$FORCE" = 1 ] || { echo "$dest already exists; use --force to replace it." >&2; exit 1; }
    rm -rf "$dest"
  fi
  if [ "$LINK" = 1 ]; then ln -s "$REPO/skills/$skill" "$dest"; else cp -R "$REPO/skills/$skill" "$dest"; fi
  echo "Installed $dest"
done
