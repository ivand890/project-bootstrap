#!/usr/bin/env bash
# Records the provider and model of a delegation role in .claude/init-project.json, where
# the delegate skill reads it. Other keys in the file are kept.
# Usage: set-delegate.sh <dir> <role> <provider> <model>        the role's only target
#        set-delegate.sh <dir> <role> --add <provider> <model>  one more, after the others
#        set-delegate.sh <dir> <role> --unset
# Roles: implement, review, mechanical, fallback. Only review and fallback take a list.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
USAGE="Usage: set-delegate.sh <dir> <implement|review|mechanical|fallback> [--add] <provider> <model> | <dir> <role> --unset"
[ $# -ge 3 ] || { echo "$USAGE" >&2; exit 2; }
DIR="$(cd "$1" && pwd -P)"
ROLE="$2"
case "$ROLE" in
  implement|review|mechanical|fallback) ;;
  *) echo "Not a role: $ROLE" >&2; echo "$USAGE" >&2; exit 2 ;;
esac
UNSET=0; ADD=0; PROVIDER=""; MODEL=""
if [ "$3" = "--unset" ]; then
  UNSET=1
else
  if [ "$3" = "--add" ]; then
    case "$ROLE" in review|fallback) ;; *) echo "The $ROLE role takes one target, not a list" >&2; exit 2 ;; esac
    ADD=1; shift
  fi
  PROVIDER="${3:-}"; MODEL="${4:-}"
  [ -n "$MODEL" ] || { echo "$USAGE" >&2; exit 2; }
  # Both ids end up in prompts and tool calls, so accept only what an id looks like.
  case "$PROVIDER" in *[!A-Za-z0-9._-]*) echo "Not a provider id: $PROVIDER" >&2; exit 2 ;; esac
  case "$MODEL" in *[!A-Za-z0-9._:/-]*) echo "Not a model id: $MODEL" >&2; exit 2 ;; esac
fi
FILE="$DIR/.claude/init-project.json"
current='{}'
if [ -s "$FILE" ]; then
  current="$(jq -c 'if type == "object" then . else error("not an object") end' "$FILE" 2>/dev/null)" \
    || { echo "$FILE is not a JSON object; not touching it" >&2; exit 2; }
fi
# codexModel is the form from before roles existed: implement on provider codex. Writing
# implement replaces it, so the file never names two models for the same role.
if [ "$UNSET" = 1 ]; then
  new="$(jq -c --arg r "$ROLE" '
    (if (.delegates | type) == "object" then del(.delegates[$r]) else . end)
    | (if $r == "implement" then del(.codexModel) else . end)
    | (if .delegates == {} then del(.delegates) else . end)' <<< "$current")"
elif [ "$ADD" = 1 ]; then
  # One target is stored as an object and several as a list; a target already there stays put.
  new="$(jq -c --arg r "$ROLE" --arg p "$PROVIDER" --arg m "$MODEL" '
    {provider: $p, model: $m} as $t
    | (if (.delegates | type) == "object" then . else .delegates = {} end)
    | (.delegates[$r] | if type == "array" then . elif type == "object" then [.] else [] end) as $have
    | .delegates[$r] = (if ($have | index($t)) != null then $have else $have + [$t] end
        | if length == 1 then .[0] else . end)' <<< "$current")"
else
  new="$(jq -c --arg r "$ROLE" --arg p "$PROVIDER" --arg m "$MODEL" '
    (if (.delegates | type) == "object" then . else .delegates = {} end)
    | .delegates[$r] = {provider: $p, model: $m}
    | (if $r == "implement" then del(.codexModel) else . end)' <<< "$current")"
fi
if [ "$new" = "$current" ]; then
  if [ "$UNSET" = 1 ]; then echo "  ok $ROLE delegate already unset"
  elif [ "$ADD" = 1 ]; then echo "  ok $ROLE delegates already include $PROVIDER/$MODEL"
  else echo "  ok $ROLE delegate already $PROVIDER/$MODEL"; fi
  exit 0
fi
mkdir -p "$DIR/.claude"
jq --indent 2 . <<< "$new" | atomic_write "$FILE"
if [ "$UNSET" = 1 ]; then
  echo "  -> removed the $ROLE delegate from .claude/init-project.json"
elif [ "$ADD" = 1 ]; then
  echo "  -> added $PROVIDER/$MODEL to the $ROLE delegates in .claude/init-project.json"
else
  echo "  -> recorded $ROLE delegate $PROVIDER/$MODEL in .claude/init-project.json"
fi
