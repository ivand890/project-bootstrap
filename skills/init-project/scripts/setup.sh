#!/usr/bin/env bash
# Deterministic part of init-project: Claude Code plugins, permissions, the managed
# CLAUDE.md block, Codex trust and suggested project scripts. Idempotent.
# Usage: setup.sh <dir> [--with a,b] [--without a,b] [--profile auto|orchestrated|base]
#                 [--lang en|es] [--dry-run] [--no-install] [--no-trust] [--update] [--force]
# --update: mode used by update-all.sh. Honours the plugins already enabled, installs
#           nothing and postpones the project if writing would dirty a working branch.
# --force:  replaces the CLAUDE.md block even if it was edited by hand.
# Lines starting with STATUS: are the machine-readable result; the rest is for people.
set -euo pipefail

SCRIPTS_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$SCRIPTS_DIR/lib.sh"

USAGE="Usage: setup.sh <dir> [--with a,b] [--without a,b] [--profile auto|orchestrated|base] [--lang en|es] [--dry-run] [--no-install] [--no-trust] [--update] [--force]"
DIR=""; WITH=""; WITHOUT=""; PROFILE="auto"; DOC_LANG=""; DRY=0; INSTALL=1; TRUST=1; UPDATE=0; FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --with) WITH="${2:?--with needs a value}"; shift 2 ;;
    --without) WITHOUT="${2:?--without needs a value}"; shift 2 ;;
    --profile) PROFILE="${2:?--profile needs a value}"; shift 2 ;;
    --lang) DOC_LANG="${2:?--lang needs a value}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    --no-install) INSTALL=0; shift ;;
    --no-trust) TRUST=0; shift ;;
    --update) UPDATE=1; INSTALL=0; shift ;;
    --force) FORCE=1; shift ;;
    -*) echo "Unknown option: $1" >&2; exit 2 ;;
    *) DIR="$1"; shift ;;
  esac
done
[ -n "$DIR" ] || { echo "$USAGE" >&2; exit 2; }
[ -d "$DIR" ] || { echo "Not a directory: $DIR" >&2; exit 2; }
case "$PROFILE" in auto|orchestrated|base) ;; *) echo "Invalid profile: $PROFILE" >&2; exit 2 ;; esac
command -v jq >/dev/null || { echo "jq is required (brew install jq, apt install jq, ...)" >&2; exit 1; }

DIR="$(project_root "$DIR")"
real_home="$(cd "$HOME" && pwd -P)"
case "$DIR" in
  /|"$real_home"|"$real_home"/.t3/scratch|"$real_home"/.t3/scratch/*)
    echo "Refusing to initialize $DIR: it is not a project. Pass the project path." >&2; exit 2 ;;
esac

say() { printf '%s\n' "$*"; }
in_csv() { case ",$2," in *",$1,"*) return 0 ;; *) return 1 ;; esac; }
CLAUDE_MD="$DIR/CLAUDE.md"
SETTINGS="$DIR/.claude/settings.json"

# --- 1. Profile and language -------------------------------------------------
existing=""
if grep -qF "$ORCH_BEGIN" "$CLAUDE_MD" 2>/dev/null || grep -qE "$UNMARKED_HEADING" "$CLAUDE_MD" 2>/dev/null; then existing=orchestrated
elif grep -qF "$BASE_BEGIN" "$CLAUDE_MD" 2>/dev/null; then existing=base
fi
if [ -n "$existing" ] && [ "$PROFILE" != auto ] && [ "$PROFILE" != "$existing" ]; then
  echo "CLAUDE.md already uses the $existing profile. Remove its block first to switch to $PROFILE." >&2; exit 2
fi
if [ -n "$existing" ]; then PROFILE="$existing"
elif [ "$PROFILE" = auto ]; then
  if { [ -n "${T3CODE_THREAD_ID:-}" ] || [ -d "$HOME/.t3" ]; } && { command -v codex >/dev/null || [ -d "$HOME/.codex" ]; }; then
    PROFILE=orchestrated
  else
    PROFILE=base
  fi
fi

if [ -z "$DOC_LANG" ] && grep -qE '^# (Orquestación|Límites del proyecto)' "$CLAUDE_MD" 2>/dev/null; then DOC_LANG=es; fi
[ -n "$DOC_LANG" ] || DOC_LANG="$(config_get lang "")"
if [ -z "$DOC_LANG" ]; then case "${LANG:-}" in es*) DOC_LANG=es ;; *) DOC_LANG=en ;; esac; fi
[ -d "$SKILL_DIR/templates/$DOC_LANG" ] || { echo "No templates for language: $DOC_LANG" >&2; exit 2; }

# --- 2. Postpone in --update mode ---------------------------------------------
if [ "$UPDATE" = 1 ]; then
  # Writing tracked files outside the default branch would slip them into that branch.
  git_dir="$(git -C "$DIR" rev-parse --absolute-git-dir 2>/dev/null || true)"
  if [ -n "$git_dir" ]; then
    if [ -e "$git_dir/MERGE_HEAD" ] || [ -d "$git_dir/rebase-merge" ] || [ -d "$git_dir/rebase-apply" ]; then
      say "STATUS:postponed:merge or rebase in progress"; exit 0
    fi
    branch="$(git -C "$DIR" branch --show-current 2>/dev/null || true)"
    default="$(git -C "$DIR" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || true)"
    default="${default#origin/}"
    if [ -z "$default" ]; then
      for c in main master; do
        if git -C "$DIR" show-ref -q --verify "refs/heads/$c"; then default="$c"; break; fi
      done
    fi
    if [ "$branch" != "$default" ] && [ -n "$(git -C "$DIR" ls-files -- CLAUDE.md .claude/settings.json)" ]; then
      say "STATUS:postponed:on branch ${branch:-detached} (default is ${default:-unknown})"; exit 0
    fi
  fi
fi

# --- 3. Detect the stack ------------------------------------------------------
NPM_DEPS=""; MANIFESTS=""
while IFS= read -r rel; do
  d="$DIR/$rel"
  if [ -f "$d/package.json" ]; then
    NPM_DEPS+="$(jq -r '[(.dependencies // {}), (.devDependencies // {})] | add // {} | keys[]' "$d/package.json" 2>/dev/null || true)"$'\n'
  fi
  for f in "$d"/pyproject.toml "$d"/requirements*.txt "$d"/Pipfile "$d"/setup.py "$d"/Gemfile "$d"/go.mod "$d"/Cargo.toml \
           "$d"/composer.json "$d"/mix.exs "$d"/pubspec.yaml "$d"/build.gradle "$d"/build.gradle.kts "$d"/pom.xml "$d"/*.csproj; do
    if [ -f "$f" ]; then MANIFESTS+="$(cat "$f")"$'\n'; fi
  done
done < <(project_dirs "$DIR")

integration_matches() { # file
  local f="$1" npm pkg pat rel
  [ "$(jq -r '.detect.always // false' "$f")" = true ] && return 0
  npm="$(jq -r '.detect.npm // ""' "$f")"
  if [ -n "$npm" ] && grep -Eq "$npm" <<< "$NPM_DEPS"; then return 0; fi
  pkg="$(jq -r '(.detect.pkg // []) | join("|")' "$f")"
  if [ -n "$pkg" ] && grep -Eq "(^|[^[:alnum:]_-])($pkg)([^[:alnum:]_-]|\$)" <<< "$MANIFESTS"; then return 0; fi
  while IFS= read -r pat; do
    [ -n "$pat" ] || continue
    while IFS= read -r rel; do
      has_glob "$DIR/$rel/$pat" && return 0
    done < <(project_dirs "$DIR")
  done < <(jq -r '(.detect.files // [])[]' "$f")
  return 1
}

plugin_id() { case "$1" in *@*) echo "$1" ;; *) echo "$1@claude-plugins-official" ;; esac; }

# A project already initialized decides its plugins, also when cloned on another machine.
RESPECT="$UPDATE"
if [ -n "$existing" ] && [ -z "$WITH$WITHOUT" ]; then RESPECT=1; fi
enabled=""
[ "$RESPECT" = 0 ] || enabled="$(jq -r '(.enabledPlugins // {}) | to_entries[] | select(.value == true) | .key' "$SETTINGS" 2>/dev/null || true)"

active=(); plugins=(); known_ids=""
for f in "$SKILL_DIR"/integrations/*.json; do
  id="$(jq -r .id "$f")"; plugin="$(jq -r '.plugin // ""' "$f")"
  known_ids="$known_ids,$id"
  want="$(jq -r '.profile // ""' "$f")"
  if [ -n "$want" ] && [ "$want" != "$PROFILE" ]; then continue; fi
  matched=0; if integration_matches "$f"; then matched=1; fi
  if [ "$RESPECT" = 1 ]; then
    if [ -z "$plugin" ] || grep -qxF "$plugin" <<< "$enabled"; then
      active+=("$f"); [ -z "$plugin" ] || plugins+=("$plugin")
    elif [ "$matched" = 1 ]; then
      # Suggested integrations apply without their plugin, as on the first run.
      [ "$(jq -r '.install // ""' "$f")" != suggest ] || active+=("$f")
      say "  ? suggestion: the stack uses $id, which is not enabled"; say "STATUS:hint:$id"
    fi
    continue
  fi
  if in_csv "$id" "$WITHOUT"; then continue; fi
  if in_csv "$id" "$WITH" || { [ "$matched" = 1 ] && [ "$(jq -r '.install // ""' "$f")" = auto ]; }; then
    active+=("$f"); [ -z "$plugin" ] || plugins+=("$plugin")
  elif [ "$matched" = 1 ]; then
    active+=("$f")
    if [ -n "$plugin" ]; then say "  ? suggestion: the stack uses $id (enable its plugin with --with $id)"; say "STATUS:hint:$id"; fi
  fi
done
if [ "$RESPECT" = 0 ]; then
  IFS=',' read -r -a extra <<< "$WITH"
  for p in ${extra[@]+"${extra[@]}"}; do
    if [ -n "$p" ] && ! in_csv "$p" "$known_ids"; then plugins+=("$(plugin_id "$p")"); fi
  done
fi

say "Project: $DIR"
say "Profile: $PROFILE"
say "Block language: $DOC_LANG"
say "Plugins: ${plugins[*]+"${plugins[*]}"}"

# --- 4. Install plugins (project scope) ---------------------------------------
INSTALLED="$HOME/.claude/plugins/installed_plugins.json"
is_installed() {
  [ -f "$INSTALLED" ] && jq -e --arg k "$1" --arg d "$DIR" \
    '(.plugins[$k] // []) | map(select(.scope == "user" or .projectPath == $d)) | length > 0' \
    "$INSTALLED" >/dev/null
}

if [ "$INSTALL" = 1 ] && [ "$DRY" = 0 ] && ! command -v claude >/dev/null; then
  say "  ! claude is not on PATH: plugins were not installed"; say "STATUS:failed:claude CLI not found"
  INSTALL=0
fi
if [ "$INSTALL" = 1 ]; then
  for f in ${active[@]+"${active[@]}"}; do
    while IFS=$'\t' read -r name repo; do
      [ -n "$name" ] || continue
      if [ "$DRY" = 1 ]; then say "  [dry-run] would add marketplace $repo if missing"; continue; fi
      if ! claude plugin marketplace list 2>/dev/null | grep -q "$name"; then
        claude plugin marketplace add "$repo" || { say "  x could not add marketplace $repo"; say "STATUS:failed:marketplace $repo"; }
      fi
    done < <(jq -r '(.marketplace // {}) | to_entries[] | [.key, .value.source.repo] | @tsv' "$f")
  done
  for id in ${plugins[@]+"${plugins[@]}"}; do
    if is_installed "$id"; then
      say "  ok $id already installed"
    elif [ "$DRY" = 1 ]; then
      say "  [dry-run] would install $id"
    else
      say "  -> installing $id"
      ( cd "$DIR" && claude plugin install "$id" --scope project ) || { say "  x failed: $id (retry: claude plugin install $id --scope project)"; say "STATUS:failed:$id"; }
    fi
  done
fi

# --- 5. .claude/settings.json: plugins, marketplaces and permissions ----------
current='{}'
if [ -s "$SETTINGS" ]; then
  current="$(cat "$SETTINGS")"
  jq -e 'type == "object"' <<< "$current" >/dev/null 2>&1 || { echo "$SETTINGS is not a valid JSON object; fix it and retry." >&2; exit 1; }
fi
enabled_json='{}'
if [ "$RESPECT" = 0 ] && [ -n "${plugins[*]+x}" ]; then
  enabled_json="$(printf '%s\n' "${plugins[@]}" | jq -R . | jq -s 'map({(.): true}) | add')"
fi
# --without also turns off a plugin an earlier run enabled. Its permission rules stay:
# they only add caution.
disabled=()
if [ "$RESPECT" = 0 ]; then
  IFS=',' read -r -a skip <<< "$WITHOUT"
  for p in ${skip[@]+"${skip[@]}"}; do
    [ -n "$p" ] || continue
    if in_csv "$p" "$known_ids"; then p="$(jq -r '.plugin // ""' "$SKILL_DIR/integrations/$p.json")"; else p="$(plugin_id "$p")"; fi
    if [ -n "$p" ] && jq -e --arg p "$p" '.enabledPlugins[$p] == true' <<< "$current" >/dev/null; then
      disabled+=("$p"); say "  -> disabling $p"
    fi
  done
fi
disabled_json="$(printf '%s\n' ${disabled[@]+"${disabled[@]}"} | jq -R . | jq -cs 'map(select(. != ""))')"
merged="$(jq -s --argjson enabled "$enabled_json" --argjson disabled "$disabled_json" '
  def uniq: reduce .[] as $x ([]; if index([$x]) then . else . + [$x] end);
  .[0] as $cur | .[1:] as $pre |
  $cur
  | .enabledPlugins = (($cur.enabledPlugins // {}) + $enabled)
  | reduce $disabled[] as $p (.; .enabledPlugins[$p] = false)
  | .extraKnownMarketplaces = (($cur.extraKnownMarketplaces // {}) + ($pre | map(.marketplace // {}) | add))
  | .permissions.ask = ((($cur.permissions.ask // []) + ($pre | map(.ask // []) | add)) | uniq)
  | .permissions.deny = ((($cur.permissions.deny // []) + ($pre | map(.deny // []) | add)) | uniq)
  | if (.enabledPlugins | length) == 0 then del(.enabledPlugins) else . end
  | if (.extraKnownMarketplaces | length) == 0 then del(.extraKnownMarketplaces) else . end
  | if (.permissions.ask | length) == 0 then del(.permissions.ask) else . end
  | if (.permissions.deny | length) == 0 then del(.permissions.deny) else . end
' <(printf '%s' "$current") "${active[@]}")"

if [ "$merged" != "$(jq . <<< "$current")" ]; then
  say "  -> updating .claude/settings.json"; say "STATUS:changed:settings"
  if [ "$DRY" = 1 ]; then
    diff <(jq . <<< "$current") <(printf '%s\n' "$merged") || true
  else
    mkdir -p "$DIR/.claude"; printf '%s\n' "$merged" | atomic_write "$SETTINGS"
  fi
else
  say "  ok .claude/settings.json up to date"
fi

# --- 6. Managed block in CLAUDE.md --------------------------------------------
if [ "$PROFILE" = orchestrated ]; then BEGIN="$ORCH_BEGIN"; END="$ORCH_END"; template=orchestration.md
else BEGIN="$BASE_BEGIN"; END="$BASE_END"; template=guardrails.md; fi

limits=""
for f in "${active[@]}"; do
  lines="$(jq -r --arg l "$DOC_LANG" '(.limits[$l] // .limits.en // [])[] | "- " + .' "$f")"
  [ -z "$lines" ] || limits+=$'\n'"$lines"
done
body="$(cat "$SKILL_DIR/templates/$DOC_LANG/$template")${limits}"
# The hash reveals hand edits inside the block.
body_sha() { if command -v shasum >/dev/null; then shasum -a 256; else sha256sum; fi | cut -c1-12; }
block="$BEGIN"$'\n'"$body"$'\n'"$END sha=$(printf '%s\n' "$body" | body_sha) -->"

if [ -f "$CLAUDE_MD" ] && grep -qF "$BEGIN" "$CLAUDE_MD"; then
  n_begin="$(grep -cxF "$BEGIN" "$CLAUDE_MD" || true)"
  n_end="$(grep -cF "$END" "$CLAUDE_MD" || true)"
  first_begin="$(grep -nxF "$BEGIN" "$CLAUDE_MD" | head -n 1 | cut -d: -f1 || true)"
  first_end="$(grep -nF "$END" "$CLAUDE_MD" | head -n 1 | cut -d: -f1 || true)"
  # A missing end marker would swallow everything below the block, so never rewrite it.
  if [ "$n_begin" != 1 ] || [ "$n_end" != 1 ] || [ "$first_begin" -ge "$first_end" ]; then
    say "  ! CLAUDE.md block markers are malformed (need exactly one BEGIN followed by one END); not touching it"
    say "STATUS:blocked:malformed markers"
  else
    stored="$(sed -n "s/^.*END:[a-z0-9-]* sha=\([0-9a-f]*\) -->\$/\1/p" "$CLAUDE_MD")"
    actual="$(awk -v b="$BEGIN" -v e="$END" '$0 == b { on = 1; next } index($0, e) == 1 { on = 0 } on' "$CLAUDE_MD" | body_sha)"
    blk_file="$(mktemp)"; printf '%s\n' "$block" > "$blk_file"
    new="$(awk -v b="$BEGIN" -v e="$END" -v f="$blk_file" '
      $0 == b { while ((getline line < f) > 0) print line; skip = 1; next }
      index($0, e) == 1 { skip = 0; next }
      !skip { print }' "$CLAUDE_MD")"
    rm -f "$blk_file"
    if [ "$new" = "$(cat "$CLAUDE_MD")" ]; then
      say "  ok CLAUDE.md up to date"
    elif [ "$stored" != "$actual" ] && [ "$FORCE" = 0 ]; then
      say "  ! CLAUDE.md block was edited by hand; not touching it (--force replaces it)"
      say "STATUS:blocked:edited by hand"
    else
      say "  -> updating the managed block in CLAUDE.md"; say "STATUS:changed:claude_md"
      [ "$DRY" = 1 ] || printf '%s\n' "$new" | atomic_write "$CLAUDE_MD"
    fi
  fi
elif [ -f "$CLAUDE_MD" ] && grep -qE "$UNMARKED_HEADING" "$CLAUDE_MD"; then
  say "  ! CLAUDE.md has an orchestration section without markers; not touching it."
  say "    To migrate: replace it with templates/$DOC_LANG/$template and keep the project's own limits."
  say "STATUS:unmarked"
else
  say "  -> adding the managed block to CLAUDE.md"; say "STATUS:changed:claude_md"
  if [ "$DRY" = 0 ]; then
    {
      if [ ! -e "$CLAUDE_MD" ] && [ -f "$DIR/AGENTS.md" ]; then printf '@AGENTS.md\n\n'; fi
      if [ -s "$CLAUDE_MD" ]; then cat "$CLAUDE_MD"; printf '\n'; fi
      printf '%s\n' "$block"
    } > "$DIR/.claude-md.init-project.tmp"
    atomic_write "$CLAUDE_MD" < "$DIR/.claude-md.init-project.tmp"
    rm -f "$DIR/.claude-md.init-project.tmp"
  fi
fi

[ "$UPDATE" = 1 ] && exit 0

# Standing limits are the user's to write, so only point at the missing section.
if [ "$PROFILE" = orchestrated ] && ! grep -qsE "$STANDING_HEADING" "$DIR/AGENTS.md" "$CLAUDE_MD"; then
  say "  ? suggestion: AGENTS.md has no \"Standing limits for delegates\" section for this project's own rules"
  say "STATUS:hint:standing_limits"
fi

# --- 7. Codex trust -----------------------------------------------------------
if [ "$PROFILE" = orchestrated ] && [ "$TRUST" = 1 ]; then
  if ! command -v codex >/dev/null && [ ! -d "$HOME/.codex" ]; then
    say "  ! Codex is not installed on this machine: trust not configured"; say "STATUS:failed:codex not installed"
  else
    level="$(codex_trust_level "$DIR")"
    case "$level" in
      trusted) say "  ok Codex already trusts the project" ;;
      none|"")
        say "  -> marking the project as trusted in ~/.codex/config.toml"; say "STATUS:changed:codex_trust"
        if [ "$DRY" = 0 ]; then
          mkdir -p "$(dirname "$CODEX_CFG")"
          if [ "$level" = none ]; then
            # The section exists without trust_level: fill it in rather than repeat the table,
            # which would make the file invalid TOML.
            codex_fill_trust "$DIR" | atomic_write "$CODEX_CFG"
          else
            printf '\n%s\ntrust_level = "trusted"\n' "$(codex_section_dq "$DIR")" >> "$CODEX_CFG"
          fi
        fi ;;
      unknown)
        say "  ! ~/.codex/config.toml names the project in a form this script does not edit; leaving it."
        say "STATUS:kept:codex_trust unknown" ;;
      *)
        # An explicit choice by the user; do not override it.
        say "  ! Codex has the project as trust_level = \"$level\"; leaving it. Change it in ~/.codex/config.toml to trust it."
        say "STATUS:kept:codex_trust $level" ;;
    esac
  fi
fi

# --- 8. Project scripts (registered by the skill through T3's MCP tools) ------
say ""
say "SCRIPTS_JSON=$(bash "$SCRIPTS_DIR/project-scripts.sh" "$DIR")"
