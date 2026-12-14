#!/usr/bin/env bash
# Sourced by setup.sh. Stage and validate the entire migration before writing anything.
# shellcheck shell=bash
body_sha() {
  if command -v shasum >/dev/null; then shasum -a 256; else sha256sum; fi | cut -c1-12
}

blocked() { say "STATUS:blocked:$1"; exit 0; }

# Strip exactly one known, intact block, preserving all other lines for reassembly.
strip_block() { # input output
  local input="$1" output="$2" marker end stored actual
  if [ ! -e "$input" ]; then : > "$output"; return; fi
  [ -f "$input" ] || blocked "unexpected file type $input"
  cat "$input" > "$stage/source"
  if ! grep -qE '<!-- (BEGIN|END):(t3-(codex-)?orchestration|init-project-guardrails)' "$stage/source"; then
    cp "$stage/source" "$output"
  else
    marker="$(grep -E '^<!-- BEGIN:(t3-(codex-)?orchestration|init-project-guardrails) -->$' "$stage/source" || true)"
    case "$marker" in
      "$ORCH_BEGIN"|"$OLD_ORCH_BEGIN") [ "$PROFILE" = orchestrated ] || blocked "conflicting profiles" ;;
      "$BASE_BEGIN") [ "$PROFILE" = base ] || blocked "conflicting profiles" ;;
      *) blocked "malformed markers in $input" ;;
    esac
    end="${marker/BEGIN:/END:}"; end="${end% -->}"
    : > "$stage/body"
    # Check order, duplicates, and truncated markers even with --force.
    awk -v b="$marker" -v e="$end" -v body="$stage/body" -v sha="$stage/sha" '
      /<!-- (BEGIN|END):(t3-(codex-)?orchestration|init-project-guardrails)/ {
        if ($0 == b && !state) state=1
        else if (state==1 && $0 ~ ("^" e "( sha=[0-9a-f]+)? -->$")) {
          print $3 > sha
          state=2
        } else exit 1
        next
      }
      state==1 { print > body; next }
      { print }
      END { if (state!=2) exit 1 }
    ' "$stage/source" > "$output" || blocked "malformed markers in $input"
    stored="$(cat "$stage/sha")"
    actual="$(body_sha < "$stage/body")"
    if [ "$stored" != "sha=$actual" ] && [ "$FORCE" = 0 ]; then blocked "edited by hand in $input"; fi
  fi
  if grep -qE "$UNMARKED_HEADING" "$output"; then say "STATUS:unmarked"; exit 0; fi
}

# Whole generated files have a final checksum comment. An unrelated file never
# becomes managed, even with --force.
seal_file() { # name comment-prefix comment-suffix
  local path="$DIR/.agents/$1" stored actual
  [ ! -L "$path" ] || blocked "symlink $path"
  if [ -e "$path" ]; then
    [ -f "$path" ] || blocked "unexpected file type $path"
    stored="$(tail -n 1 "$path")"
    case "$stored" in "$2 project-bootstrap sha="*"$3") ;; *) blocked "unmanaged $path" ;; esac
    actual="$(sed '$d' "$path" | body_sha)"
    if [ "$stored" != "$2 project-bootstrap sha=$actual$3" ] && [ "$FORCE" = 0 ]; then
      blocked "edited by hand in $path"
    fi
  fi
  actual="$(body_sha < "$stage/.agents/$1")"
  printf '%s project-bootstrap sha=%s%s\n' "$2" "$actual" "$3" >> "$stage/.agents/$1"
}

stage_project() {
  local agents="$DIR/AGENTS.md" shared=0 template begin end limits="" lines body f name source_file dest
  stage="$(mktemp -d)"
  trap 'rm -rf "$stage"' EXIT
  mkdir "$stage/.agents"
  for f in "$DIR/.agents" "$DIR/.claude"; do
    if [ -e "$f" ] && [ ! -d "$f" ]; then blocked "expected directory $f"; fi
  done
  for f in "$DIR/.agents" "$DIR/.claude" "$SETTINGS"; do
    [ ! -L "$f" ] || blocked "symlink $f"
  done
  # Preserve a shared rules file in either link direction without importing itself.
  if [ -L "$CLAUDE_MD" ] || [ -L "$agents" ]; then
    if [ -L "$CLAUDE_MD" ] && [ ! -L "$agents" ]; then
      case "$(readlink "$CLAUDE_MD")" in AGENTS.md|./AGENTS.md|"$agents") shared=1 ;; *) blocked "unexpected CLAUDE.md link" ;; esac
    elif [ -L "$agents" ] && [ ! -L "$CLAUDE_MD" ]; then
      case "$(readlink "$agents")" in CLAUDE.md|./CLAUDE.md|"$CLAUDE_MD") shared=1; agents="$CLAUDE_MD" ;; *) blocked "unexpected AGENTS.md link" ;; esac
    else blocked "ambiguous instruction links"; fi
  fi
  strip_block "$agents" "$stage/AGENTS.md"
  if grep -qxE '@(\./)?CLAUDE\.md[[:space:]]*' "$stage/AGENTS.md"; then
    blocked "AGENTS.md imports CLAUDE.md, would create an import cycle"
  fi
  if [ "$shared" = 0 ]; then
    strip_block "$CLAUDE_MD" "$stage/CLAUDE.md"
    if ! grep -qxE '@(\./)?AGENTS\.md[[:space:]]*' "$stage/CLAUDE.md"; then
      { printf '@AGENTS.md\n'; cat "$stage/CLAUDE.md"; } > "$stage/import"
      mv "$stage/import" "$stage/CLAUDE.md"
    fi
  fi
  if [ "$PROFILE" = orchestrated ]; then
    template=router.md; begin="$ORCH_BEGIN"; end="$ORCH_END"
    cat "$SKILL_DIR/templates/$DOC_LANG/orchestration.md" > "$stage/.agents/orchestration.md"
    # Compile from the bundled skill so the standalone protocol stays in sync.
    printf '\n' >> "$stage/.agents/orchestration.md"
    sed -n '/^# Delegate with T3/,$p' "$SKILL_DIR/../delegate/SKILL.md" >> "$stage/.agents/orchestration.md"
    grep -q '^# Delegate with T3' "$stage/.agents/orchestration.md" || blocked "missing delegate protocol"
    seal_file orchestration.md '<!--' ' -->'
    cp "$SCRIPTS_DIR/resolve-delegate.sh" "$stage/.agents/resolve-delegate.sh"
    seal_file resolve-delegate.sh '#' ''
  else
    template=guardrails.md; begin="$BASE_BEGIN"; end="$BASE_END"
  fi
  for f in "$@"; do
    lines="$(jq -r --arg l "$DOC_LANG" '(.limits[$l] // .limits.en // [])[] | "- " + .' "$f")"
    [ -z "$lines" ] || limits+=$'\n'"$lines"
  done
  body="$(cat "$SKILL_DIR/templates/$DOC_LANG/$template")${limits}"
  # Keep the block in place on upgrades, including any notes below the end marker.
  printf '%s\n%s\n%s sha=%s -->\n' "$begin" "$body" "$end" "$(printf '%s\n' "$body" | body_sha)" > "$stage/block"
  if [ -f "$agents" ] && grep -qF "$begin" "$agents"; then
    awk -v b="$begin" -v e="$end" -v f="$stage/block" '
      $0 == b { while ((getline line < f) > 0) print line; skip = 1; next }
      index($0, e) == 1 { skip = 0; next }
      !skip { print }' "$agents" > "$stage/AGENTS.md"
  else
    if [ -s "$stage/AGENTS.md" ]; then printf '\n' >> "$stage/AGENTS.md"; fi
    cat "$stage/block" >> "$stage/AGENTS.md"
  fi
  for name in config night-factory council; do
    source_file="$(project_config "$DIR" "$name")"
    dest=".agents/$name.json"
    [ ! -L "$source_file" ] || blocked "symlink $source_file"
    if [ -e "$source_file" ]; then
      [ -f "$source_file" ] || blocked "unexpected file type $source_file"
      jq -es 'length == 1 and (.[0] | type == "object")' "$source_file" >/dev/null || blocked "config_invalid $source_file"
      if [ "$source_file" != "$DIR/$dest" ]; then cp -p "$source_file" "$stage/$dest"; fi
    elif [ "$name" = config ] && [ "$PROFILE" = orchestrated ]; then
      printf '{}\n' > "$stage/$dest"
    fi
  done
}

apply_project() {
  local file
  for file in .agents/config.json .agents/night-factory.json .agents/council.json .agents/resolve-delegate.sh .agents/orchestration.md AGENTS.md CLAUDE.md; do
    [ -f "$stage/$file" ] || continue
    if [ -f "$DIR/$file" ] && cmp -s "$stage/$file" "$DIR/$file"; then continue; fi
    say "STATUS:changed:$file"
    if [ "$DRY" = 0 ]; then
      case "$file" in .agents/*) mkdir -p "$DIR/.agents" ;; esac
      atomic_write "$DIR/$file" < "$stage/$file"
    fi
  done
}
