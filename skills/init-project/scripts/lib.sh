#!/usr/bin/env bash
# Shared helpers for init-project. Source only. Must stay compatible with bash 3.2 (macOS).
# shellcheck shell=bash

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/init-project"
READY_FILE="$CONFIG_DIR/ready"
CODEX_CFG="$HOME/.codex/config.toml"
# Pre-open-source location of the ready list; read so existing machines stay ready.
LEGACY_READY_FILE="$HOME/.claude/init-proyecto/ready"

OLD_ORCH_BEGIN='<!-- BEGIN:t3-codex-orchestration -->'
ORCH_BEGIN='<!-- BEGIN:t3-orchestration -->'
ORCH_END='<!-- END:t3-orchestration'
BASE_BEGIN='<!-- BEGIN:init-project-guardrails -->'
BASE_END='<!-- END:init-project-guardrails'
UNMARKED_HEADING='^# (Orquestación Claude → Codex|Claude → Codex orchestration|Orchestration in T3|Orquestación en T3)'
# "for Codex" is the heading from before delegation roles existed; both name the same section.
STANDING_HEADING='^#+ (Standing limits for (delegates|Codex)|Límites permanentes para (delegados|Codex))'

config_get() { # key default
  local value=""
  [ -f "$CONFIG_DIR/config.json" ] && value="$(jq -r --arg k "$1" '.[$k] // empty' "$CONFIG_DIR/config.json" 2>/dev/null || true)"
  printf '%s' "${value:-$2}"
}

# Main checkout of the project containing $1: repo root, and for a linked worktree the
# checkout that owns it. A home directory tracked as dotfiles does not count as the repo.
project_root() {
  local dir top common home
  dir="$(cd "$1" && pwd -P)" || return 1
  home="$(cd "$HOME" && pwd -P)"
  top="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null || true)"
  if [ -z "$top" ] || { [ "$top" = "$home" ] && [ "$dir" != "$home" ]; }; then
    printf '%s\n' "$dir"; return 0
  fi
  common="$(git -C "$top" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
  case "$common" in
    */.git) (cd "$(dirname "$common")" && pwd -P) ;;
    *) printf '%s\n' "$top" ;;
  esac
}

# Writes stdin to $1 atomically, through symlinks (CLAUDE.md -> AGENTS.md is common).
atomic_write() {
  local real="$1" link tmp
  while [ -L "$real" ]; do
    link="$(readlink "$real")"
    case "$link" in /*) real="$link" ;; *) real="$(dirname "$real")/$link" ;; esac
  done
  tmp="$(mktemp "$real.XXXXXX")"
  if [ -e "$real" ]; then cp -p "$real" "$tmp"; else chmod 644 "$tmp"; fi
  cat > "$tmp"
  mv "$tmp" "$real"
}

# Directories that may hold a project manifest, relative to the root: the root itself,
# its children and the usual monorepo folders. Samples and build output do not count.
project_dirs() {
  local root="$1" d name
  printf '.\n'
  for d in "$root"/* "$root"/apps/* "$root"/packages/* "$root"/services/* "$root"/libs/*; do
    [ -d "$d" ] || continue
    name="$(basename "$d")"
    case "$name" in
      node_modules|vendor|target|dist|build|out|examples|example|fixtures|test|tests|testdata|docs|doc|third_party|tmp|apps|packages|services|libs) continue ;;
    esac
    printf '%s\n' "${d#"$root"/}"
  done
}

has_glob() { compgen -G "$1" >/dev/null; }

dir_ecosystems() { # dir
  local d="$1"
  { [ -f "$d/package.json" ] || [ -f "$d/pnpm-workspace.yaml" ]; } && echo node
  { [ -f "$d/deno.json" ] || [ -f "$d/deno.jsonc" ]; } && [ ! -f "$d/package.json" ] && echo deno
  { [ -f "$d/pyproject.toml" ] || [ -f "$d/requirements.txt" ] || [ -f "$d/Pipfile" ] || [ -f "$d/setup.py" ]; } && echo python
  [ -f "$d/Cargo.toml" ] && echo rust
  [ -f "$d/go.mod" ] && echo go
  [ -f "$d/Gemfile" ] && echo ruby
  [ -f "$d/composer.json" ] && echo php
  { [ -f "$d/gradlew" ] || [ -f "$d/build.gradle" ] || [ -f "$d/build.gradle.kts" ]; } && echo gradle
  [ -f "$d/pom.xml" ] && echo maven
  { has_glob "$d/*.sln" || has_glob "$d/*.csproj" || has_glob "$d/*.fsproj"; } && echo dotnet
  [ -f "$d/Package.swift" ] && echo swift
  [ -f "$d/mix.exs" ] && echo elixir
  [ -f "$d/pubspec.yaml" ] && echo dart
  return 0
}

# Strings of a TOML array: `key = [...]` inside `[section]`, on one line or several.
# Comments outside strings are dropped first; the key may be quoted.
toml_list() { # file section key
  [ -f "$1" ] || return 0
  awk -v sec="$2" -v key="$3" -v q="'" '
    function uncomment(s,   i, c, out, inq) {
      out = ""; inq = ""
      for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (inq != "") {
          if (c == "\\" && inq == "\"") { out = out c substr(s, i + 1, 1); i++; continue }
          if (c == inq) inq = ""
        } else if (c == "#") break
        else if (c == "\"" || c == q) inq = c
        out = out c
      }
      return out
    }
    function closes(s,   i, c, inq) {
      inq = ""
      for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (inq != "") { if (c == inq) inq = "" } else if (c == "\"" || c == q) inq = c; else if (c == "]") return 1
      }
      return 0
    }
    { $0 = uncomment($0) }
    !buf && /^[[:space:]]*\[/ { h = $0; gsub(/[[:space:]]/, "", h); insec = (h == "[" sec "]"); next }
    insec && !buf && $0 ~ ("^[[:space:]]*[\"" q "]?" key "[\"" q "]?[[:space:]]*=") { sub(/^[^=]*=/, ""); buf = " " }
    buf { buf = buf $0 "\n"; if (closes($0)) { print buf; exit } }
  ' "$1" | grep -oE "\"[^\"]*\"|'[^']*'" | tr -d "\"'" || true
}

# JSONC (deno.jsonc and friends) as plain JSON: drops // and /* */ comments outside
# strings, then trailing commas.
jsonc_to_json() { # file
  awk '
    { src = src $0 "\n" }
    END {
      n = length(src); i = 1; out = ""
      while (i <= n) {
        c = substr(src, i, 1); d = substr(src, i, 2)
        if (instr) {
          out = out c
          if (c == "\\") { out = out substr(src, i + 1, 1); i += 2; continue }
          if (c == "\"") instr = 0
          i++; continue
        }
        if (d == "//") { while (i <= n && substr(src, i, 1) != "\n") i++; continue }
        if (d == "/*") { j = index(substr(src, i + 2), "*/"); if (!j) break; i += j + 3; continue }
        if (c == "\"") instr = 1
        out = out c; i++
      }
      gsub(/,[[:space:]]*\]/, "]", out); gsub(/,[[:space:]]*}/, "}", out)
      printf "%s", out
    }' "$1"
}

# Items of a top-level YAML list, in block form (`key:` then `- item` lines) or flow
# form (`key: [a, b]`, on one line or several). Comments outside quotes are dropped.
yaml_list() { # file key
  [ -f "$1" ] || return 0
  awk -v key="$2" -v q="'" '
    function uncomment(s,   i, c, out, inq) {
      out = ""; inq = ""
      for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (inq != "") { if (c == inq) inq = "" }
        else if (c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[ \t]/)) break
        else if (c == "\"" || c == q) inq = c
        out = out c
      }
      return out
    }
    function item(s) {
      sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s)
      gsub("^[\"" q "]|[\"" q "]$", "", s); if (s != "") print s
    }
    function flow(s,   i, c, cur, inq) {
      # Split at commas outside quotes, so a quoted glob such as apps/{a,b} stays one item.
      cur = ""; inq = ""
      for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (inq != "") { if (c == inq) inq = "" }
        else if (c == "\"" || c == q) inq = c
        else if (c == ",") { item(cur); cur = ""; continue }
        else if (c == "]") break
        cur = cur c
      }
      item(cur)
    }
    function closes(s,   i, c, inq) {
      inq = ""
      for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (inq != "") { if (c == inq) inq = "" } else if (c == "\"" || c == q) inq = c; else if (c == "]") return 1
      }
      return 0
    }
    { $0 = uncomment($0) }
    inflow { buf = buf " " $0; if (closes($0)) { flow(buf); exit }; next }
    $0 ~ ("^" key ":[[:space:]]*\\[") {
      buf = $0; sub(/^[^[]*\[/, "", buf)
      if (closes(buf)) { flow(buf); exit }
      inflow = 1; next
    }
    $0 ~ ("^" key ":[[:space:]]*$") { on = 1; next }
    on && /^[[:space:]]*-/ { s = $0; sub(/^[[:space:]]*-/, "", s); item(s); next }
    on && /^[[:space:]]*$/ { next }
    on { exit }
  ' "$1"
}

# Globs of the members a root manifest declares as its workspace; "!glob" excludes.
# Gradle, Maven and .NET builds include their modules from the root, so they cover all.
workspace_globs() { # root ecosystem
  local r="$1" f
  case "$2" in
    node)
      jq -r '.workspaces | if type == "array" then .[] elif type == "object" then (.packages // [])[] else empty end' \
        "$r/package.json" 2>/dev/null || true
      yaml_list "$r/pnpm-workspace.yaml" packages ;;
    deno)
      for f in "$r/deno.json" "$r/deno.jsonc"; do
        if [ -f "$f" ]; then jsonc_to_json "$f" | jq -r '(.workspace // []) | if type == "array" then .[] else (.members // [])[] end' 2>/dev/null || true; fi
      done ;;
    rust)
      # Cargo will not build a crate under a workspace root unless it is a member, and
      # path dependencies of members join implicitly. So every nested crate is covered
      # except those the root excludes and those that are workspace roots themselves.
      grep -qsE '^[[:space:]]*\[workspace\]' "$r/Cargo.toml" || return 0
      echo '**'
      toml_list "$r/Cargo.toml" workspace exclude | sed -e 's/^/!/' -e 'p' -e 's/$/\/**/'
      while IFS= read -r f; do
        if [ "$f" != . ] && grep -qsE '^[[:space:]]*\[workspace\]' "$r/$f/Cargo.toml"; then printf '!%s\n' "$f"; fi
      done < <(project_dirs "$r") ;;
    python)
      toml_list "$r/pyproject.toml" tool.uv.workspace members
      toml_list "$r/pyproject.toml" tool.uv.workspace exclude | sed 's/^/!/' ;;
    go)
      [ -f "$r/go.work" ] && awk '
        { sub(/\/\/.*$/, "") }
        /^use[[:space:]]*\(/ { on = 1; next }
        on && /^[[:space:]]*\)/ { on = 0; next }
        on { print; next }
        /^use[[:space:]]/ { sub(/^use[[:space:]]+/, ""); print }
      ' "$r/go.work" | tr -d ' \t"'
      return 0 ;;
    dart) yaml_list "$r/pubspec.yaml" workspace ;;
    elixir) grep -oE 'apps_path:[[:space:]]*"[^"]+"' "$r/mix.exs" 2>/dev/null | sed -E 's/.*"([^"]+)"/\1\/*/' || true ;;
    gradle|maven|dotnet) echo '**' ;;
  esac
}

# Brace alternatives of a glob, one per line: apps/{a,b} -> apps/a, apps/b. Bash case
# patterns do not expand braces, but npm, pnpm and Yarn workspace globs do.
expand_braces() { # glob
  local pre rest body post alt alts
  case "$1" in *'{'*','*'}'*) ;; *) printf '%s\n' "$1"; return 0 ;; esac
  pre="${1%%\{*}"; rest="${1#*\{}"; body="${rest%%\}*}"; post="${rest#*\}}"
  IFS=',' read -r -a alts <<< "$body"
  for alt in ${alts[@]+"${alts[@]}"}; do expand_braces "$pre$alt$post"; done
}

# Matches a relative path against a workspace glob one path component at a time so `*`
# does not cross `/`, while `**` matches across any number of segments.
glob_match() { # path pattern
  local path="$1" pat="$2" p_head p_rest p_more=0 g_head g_rest g_more=0
  p_head="${path%%/*}"
  if [ "$p_head" != "$path" ]; then p_more=1; p_rest="${path#*/}"; fi
  g_head="${pat%%/*}"
  if [ "$g_head" != "$pat" ]; then g_more=1; g_rest="${pat#*/}"; fi
  if [ "$g_head" = "**" ]; then
    [ "$g_more" = 0 ] && return 0
    glob_match "$path" "$g_rest" && return 0
    [ "$p_more" = 1 ] && glob_match "$p_rest" "$pat" && return 0
    return 1
  fi
  # shellcheck disable=SC2254 # $g_head is a glob on purpose
  case "$p_head" in $g_head) ;; *) return 1 ;; esac
  if [ "$p_more" = 0 ] && [ "$g_more" = 0 ]; then return 0; fi
  if [ "$p_more" = 1 ] && [ "$g_more" = 1 ]; then glob_match "$p_rest" "$g_rest" && return 0; fi
  return 1
}

in_workspace() { # root ecosystem rel
  local glob pat neg hit=1
  while IFS= read -r glob; do
    case "$glob" in '!'*) glob="${glob#!}"; neg=1 ;; *) neg=0 ;; esac
    while IFS= read -r pat; do
      pat="${pat#./}"; pat="${pat%/}"
      [ -n "$pat" ] || continue
      if glob_match "$3" "$pat"; then
        if [ "$neg" = 1 ]; then return 1; fi
        hit=0
      fi
    done < <(expand_braces "$glob")
  done < <(workspace_globs "$1" "$2")
  return "$hit"
}

# "<relative dir> <ecosystem>" lines. A nested project is left out only when the root
# manifest of the same ecosystem declares it as a workspace member: then the root's
# commands cover it. Otherwise it gets its own commands.
project_ecosystems() { # root
  local root="$1" rel eco root_ecos=""
  while IFS= read -r rel; do
    while IFS= read -r eco; do
      [ -n "$eco" ] || continue
      if [ "$rel" = "." ]; then
        root_ecos="$root_ecos $eco "
      else
        case "$root_ecos" in *" $eco "*) if in_workspace "$root" "$eco" "$rel"; then continue; fi ;; esac
      fi
      printf '%s %s\n' "$rel" "$eco"
    done < <(dir_ecosystems "$root/$rel")
  done < <(project_dirs "$root")
}

node_pm() { # dir
  local d="$1" field
  field="$(jq -r '.packageManager // ""' "$d/package.json" 2>/dev/null || true)"
  case "$field" in pnpm@*) echo pnpm; return ;; bun@*) echo bun; return ;; yarn@*) echo yarn; return ;; npm@*) echo npm; return ;; esac
  if [ -f "$d/pnpm-lock.yaml" ] || [ -f "$d/pnpm-workspace.yaml" ]; then echo pnpm
  elif [ -f "$d/bun.lock" ] || [ -f "$d/bun.lockb" ]; then echo bun
  elif [ -f "$d/yarn.lock" ]; then echo yarn
  else echo npm
  fi
}

python_mgr() { # dir
  local d="$1"
  if [ -f "$d/uv.lock" ] || grep -qs '^\[tool\.uv' "$d/pyproject.toml"; then echo uv
  elif [ -f "$d/poetry.lock" ] || grep -qs '^\[tool\.poetry' "$d/pyproject.toml"; then echo poetry
  elif [ -f "$d/pdm.lock" ] || grep -qs '^\[tool\.pdm' "$d/pyproject.toml"; then echo pdm
  elif [ -f "$d/Pipfile" ]; then echo pipenv
  else echo pip
  fi
}

# Executable an ecosystem needs on this machine, for the doctor.
eco_tool() { # dir ecosystem
  case "$2" in
    node) node_pm "$1" ;;
    deno) echo deno ;;
    python) case "$(python_mgr "$1")" in pip) echo python3 ;; *) python_mgr "$1" ;; esac ;;
    rust) echo cargo ;;
    go) echo go ;;
    ruby) echo bundle ;;
    php) echo composer ;;
    gradle) [ -f "$1/gradlew" ] || echo gradle ;;
    maven) [ -f "$1/mvnw" ] || echo mvn ;;
    dotnet) echo dotnet ;;
    swift) echo swift ;;
    elixir) echo mix ;;
    dart) if grep -qs 'sdk: *flutter' "$1/pubspec.yaml"; then echo flutter; else echo dart; fi ;;
  esac
}

# Codex keys projects by path: [projects."<escaped>"] or the literal [projects.'<path>'].
codex_section_dq() { printf '[projects."%s"]' "$(printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')"; }

# Writing Codex's config is the one place where a parsing gap would corrupt a shared
# file, so the reader errs towards "already set": any table header naming the quoted
# path is the project's section, and any key spelled trust_level in it counts.
# Needs PDQ ("<escaped path>") and PSQ ('<path>') in the environment.
CODEX_AWK='
  function trim(t) { sub(/^[[:space:]]+/, "", t); sub(/[[:space:]]+$/, "", t); return t }
  function names_project(t) { return index(t, ENVIRON["PDQ"]) || index(t, ENVIRON["PSQ"]) }
  function is_header(t) { return t ~ /^\[/ && t !~ /^\[\[/ && t ~ /projects/ }'

codex_awk() { # dir program [file]
  local dq
  dq="$(codex_section_dq "$1")"; dq="${dq#\[projects.}"; dq="${dq%\]}"
  PDQ="$dq" PSQ="'$1'" awk -v q="'" "$CODEX_AWK$2" "${3:-$CODEX_CFG}"
}

# Prints what Codex's config says about the project:
#   (nothing)  the path is not in the file
#   none       its section exists without a trust_level
#   <level>    the trust_level value
#   unknown    the path is there in a form this reader does not follow (dotted keys,
#              inline tables, ...); callers must leave the file alone
codex_trust_level() { # dir
  [ -f "$CODEX_CFG" ] || return 0
  codex_awk "$1" '
    { t = trim($0) }
    t ~ /^\[/ { if (found) exit; if (is_header(t) && names_project(t)) { found = 1; level = "none" } else if (names_project(t)) seen = 1; next }
    found && t ~ ("^[\"" q "]?trust_level[\"" q "]?[[:space:]]*=") {
      # Only a plain one-word string is understood; anything else (multi-line strings,
      # escapes, ...) is "unknown", never mistaken for a missing value.
      v = t; sub(/^[^=]*=[[:space:]]*/, "", v); level = "unknown"
      if (match(v, "^(\"[A-Za-z_-]+\"|" q "[A-Za-z_-]+" q ")") && substr(v, RLENGTH + 1) ~ /^[[:space:]]*(#.*)?$/) level = substr(v, 2, RLENGTH - 2)
    }
    !found && names_project(t) { seen = 1 }
    END { if (found) print (level == "" ? "unknown" : level); else if (seen) print "unknown" }
  '
}

# Prints Codex's config with trust_level = "trusted" added under the project's section.
# Only for a section codex_trust_level reported as "none".
codex_fill_trust() { # dir
  codex_awk "$1" '
    { print }
    !done && is_header(trim($0)) && names_project(trim($0)) { print "trust_level = \"trusted\""; done = 1 }
  '
}

# The neutral file wins, even if invalid. Never fall back past a broken override.
project_config() { # root [config|night-factory|council]
  local root="$1" name="${2:-config}" file
  if [ "$name" = config ]; then
    set -- "$root/.agents/config.json" "$root/.claude/init-project.json" "$root/.claude/init-proyecto.json"
  else
    set -- "$root/.agents/$name.json" "$root/.claude/$name.json"
  fi
  for file in "$@"; do
    if [ -e "$file" ] || [ -L "$file" ]; then printf '%s\n' "$file"; return; fi
  done
  printf '%s\n' "$root/.agents/$name.json"
}

project_profile() {
  local file
  for file in "$1/AGENTS.md" "$1/CLAUDE.md"; do
    [ -f "$file" ] || continue
    if grep -qF -e "$ORCH_BEGIN" -e "$OLD_ORCH_BEGIN" "$file"; then echo orchestrated; return; fi
    if grep -qF "$BASE_BEGIN" "$file"; then echo base; return; fi
  done
}

codex_present() { command -v codex >/dev/null || [ -d "$HOME/.codex" ]; }
