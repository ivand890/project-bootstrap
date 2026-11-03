#!/usr/bin/env bash
# Shared helpers for init-project. Source only. Must stay compatible with bash 3.2 (macOS).
# shellcheck shell=bash

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/init-project"
READY_FILE="$CONFIG_DIR/ready"
CODEX_CFG="$HOME/.codex/config.toml"
# Pre-open-source location of the ready list; read so existing machines stay ready.
LEGACY_READY_FILE="$HOME/.claude/init-proyecto/ready"

ORCH_BEGIN='<!-- BEGIN:t3-codex-orchestration -->'
ORCH_END='<!-- END:t3-codex-orchestration'
BASE_BEGIN='<!-- BEGIN:init-project-guardrails -->'
BASE_END='<!-- END:init-project-guardrails'
UNMARKED_HEADING='^# (Orquestación Claude → Codex|Claude → Codex orchestration)'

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
  [ -f "$d/package.json" ] && echo node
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
toml_list() { # file section key
  [ -f "$1" ] || return 0
  awk -v sec="$2" -v key="$3" '
    /^[[:space:]]*\[/ { h = $0; gsub(/[[:space:]]/, "", h); insec = (h == "[" sec "]"); next }
    insec && !buf && $0 ~ ("^[[:space:]]*" key "[[:space:]]*=") { buf = " " }
    buf { buf = buf $0 "\n"; if (index($0, "]")) { print buf; exit } }
  ' "$1" | grep -oE "\"[^\"]*\"|'[^']*'" | tr -d "\"'" || true
}

# Items of a top-level YAML block list (`key:` followed by `- item` lines).
yaml_list() { # file key
  [ -f "$1" ] || return 0
  awk -v key="$2" -v q="'" '
    $0 ~ ("^" key ":[[:space:]]*$") { on = 1; next }
    on && /^[[:space:]]*-/ {
      s = $0; sub(/^[[:space:]]*-[[:space:]]*/, "", s); sub(/[[:space:]]+#.*$/, "", s)
      gsub("^[\"" q "]|[\"" q "]$", "", s); print s; next
    }
    on && /^[[:space:]]*(#.*)?$/ { next }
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
        if [ -f "$f" ]; then jq -r '(.workspace // []) | if type == "array" then .[] else (.members // [])[] end' "$f" 2>/dev/null || true; fi
      done ;;
    rust)
      toml_list "$r/Cargo.toml" workspace members
      toml_list "$r/Cargo.toml" workspace exclude | sed 's/^/!/' ;;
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
    gradle|maven|dotnet) echo '*' ;;
  esac
}

in_workspace() { # root ecosystem rel
  local pat neg hit=1
  while IFS= read -r pat; do
    case "$pat" in '!'*) pat="${pat#!}"; neg=1 ;; *) neg=0 ;; esac
    pat="${pat#./}"; pat="${pat%/}"
    [ -n "$pat" ] || continue
    # shellcheck disable=SC2254 # $pat is a glob on purpose
    case "$3" in $pat) if [ "$neg" = 1 ]; then return 1; fi; hit=0 ;; esac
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
  if [ -f "$d/pnpm-lock.yaml" ]; then echo pnpm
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

# awk helpers for Codex's config, given DQ and SQ (both forms of the section header) in
# the environment. is_project() matches a trimmed line against both forms, also with a
# trailing comment such as `[projects."x"] # note`.
CODEX_AWK='
  function trim(t) { sub(/^[[:space:]]+/, "", t); sub(/[[:space:]]+$/, "", t); return t }
  function is_project(t) {
    return t == ENVIRON["DQ"] || t == ENVIRON["SQ"] ||
      (index(t, ENVIRON["DQ"]) == 1 && substr(t, length(ENVIRON["DQ"]) + 1) ~ /^[[:space:]]*#/) ||
      (index(t, ENVIRON["SQ"]) == 1 && substr(t, length(ENVIRON["SQ"]) + 1) ~ /^[[:space:]]*#/)
  }'

# Prints the trust_level of the project's section in Codex's config: "none" when the
# section has no trust_level, nothing when there is no section. Basic ("x") and literal
# ('x') strings both count.
codex_trust_level() { # dir
  [ -f "$CODEX_CFG" ] || return 0
  DQ="$(codex_section_dq "$1")" SQ="[projects.'$1']" awk -v q="'" "$CODEX_AWK"'
    { t = trim($0) }
    t ~ /^\[/ { if (found) exit; if (is_project(t)) { found = 1; level = "none" }; next }
    found && t ~ /^trust_level[[:space:]]*=/ && match(t, "\"[^\"]*\"|" q "[^" q "]*" q) { level = substr(t, RSTART + 1, RLENGTH - 2) }
    END { if (found) print level }
  ' "$CODEX_CFG"
}

# Prints Codex's config with trust_level = "trusted" added under the project's existing
# section, for a section that has no trust_level.
codex_fill_trust() { # dir
  DQ="$(codex_section_dq "$1")" SQ="[projects.'$1']" awk "$CODEX_AWK"'
    { print }
    !done && is_project(trim($0)) { print "trust_level = \"trusted\""; done = 1 }
  ' "$CODEX_CFG"
}
