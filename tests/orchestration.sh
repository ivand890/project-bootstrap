#!/usr/bin/env bash
# Sourced by run.sh with a disposable HOME and T3 catalog.
# shellcheck shell=bash

d="$(new routing)"
bash "$S/setup.sh" "$d" --no-install --no-trust >/dev/null
config="$d/.agents/config.json"
resolver="$d/.agents/resolve-delegate.sh"
cat > "$config" <<'JSON'
{"delegates":{
  "implement":[{"provider":"offline","model":"old"},{"provider":"codex","model":"missing"},
    {"provider":"codex","model":"gpt"},{"provider":"claudeAgent","model":"opus"},{"provider":"antigravity","model":"gem"}],
  "review":[{"provider":"antigravity","model":"opus"},{"provider":"antigravity","model":"gem"},
    {"provider":"codex","model":"gpt"},{"provider":"claudeAgent","model":"opus"}],
  "fallback":[{"provider":"claudeAgent","model":"opus"},{"provider":"antigravity","model":"gem"}]
}}
JSON
before="$(cat "$config")"
resolve_target() { bash "$resolver" "$d" "$@" < "$T/active.json"; }
for scenario in "claudeAgent opus gpt gem" "codex gpt opus gem" "antigravity gem gpt opus"; do
  read -r provider model impl review <<< "$scenario"
  jq --arg p "$provider" --arg m "$model" '.inheritedProviderInstanceId=$p | .inheritedModel=$m' "$T3_CAPABILITIES_FILE" > "$T/active.json"
  target="$(resolve_target implement)"
  check "$model picks $impl to implement" '[ "$(jq -r .model <<< "$target")" = "$impl" ]' "$target"
  writers="$(jq -c '{writers:[{provider:.providerInstanceId,model}]}' <<< "$target")"
  reviewer="$(resolve_target review "$writers")"
  check "$model picks independent $review" '[ "$(jq -r .model <<< "$reviewer")" = "$review" ]' "$reviewer"
done
check "switching main model never edits roles" '[ "$before" = "$(cat "$config")" ]'
cp "$T3_CAPABILITIES_FILE" "$T/active.json"
check "mechanical inherits implement" '[ "$(resolve_target mechanical)" = "$(resolve_target implement)" ]'
out="$(resolve_target review '{"writers":[{"provider":"claudeAgent","model":"opus"},{"provider":"antigravity","model":"gem"}]}')"; rc=$?
check "all writers excluded, even across providers" '[ "$rc" = 1 ] && [ "$out" = null ]'
out="$(resolve_target implement '{"unavailable":["claudeAgent"]}')"
check "provider outage skips failed provider" '[ "$(jq -r .model <<< "$out")" = gem ]'
out="$(resolve_target fallback '{"replaces":{"provider":"claudeAgent","model":"opus"}}')"
check "escalation excludes previous model" '[ "$(jq -r .model <<< "$out")" = gem ]'
out="$(resolve_target fallback '{"replaces":{"provider":"antigravity","model":"gem"},"reason":"outage","forRole":"review","writers":[{"provider":"claudeAgent","model":"opus"}]}')"; rc=$?
check "review outage cannot return writer" '[ "$rc" = 1 ] && [ "$out" = null ]'

# A fourth model can review through either surviving provider, even if it
# shares a provider with an author. The model exclusion spans both routes.
jq '.providers[] |= if .providerInstanceId == "claudeAgent" or .providerInstanceId == "antigravity"
    then .models += [{"id":"reserve"}] else . end' "$T3_CAPABILITIES_FILE" > "$T/active.json"
for provider in claudeAgent antigravity; do
  bash "$S/set-delegate.sh" "$d" review --add "$provider" reserve >/dev/null
done
out="$(resolve_target review '{"writers":[{"provider":"claudeAgent","model":"opus"}]}')"
check "regular reviewer still wins" '[ "$(jq -r .model <<< "$out")" = gem ]'
out="$(resolve_target review '{"writers":[{"provider":"antigravity","model":"gem"}],"unavailable":["claudeAgent"]}')"
check "regular reviewer on a second route precedes reserve" '[ "$(jq -r .model <<< "$out")" = opus ]'
# Now use one route per regular reviewer, as in the three-provider setup.
jq 'del(.delegates.review[] | select(.provider == "antigravity" and .model == "opus"))' "$config" > "$d/new" && mv "$d/new" "$config"
for scenario in "claudeAgent opus antigravity" "antigravity gem claudeAgent"; do
  read -r provider model down <<< "$scenario"
  ctx="$(jq -nc --arg p "$provider" --arg m "$model" --arg d "$down" '{writers:[{provider:$p,model:$m}],unavailable:[$d]}')"
  out="$(resolve_target review "$ctx")"
  check "reserve reviewer survives $down outage" '[ "$(jq -r .providerInstanceId <<< "$out")" = "$provider" ] && [ "$(jq -r .model <<< "$out")" = reserve ]' "$out"
done
out="$(resolve_target review '{"writers":[{"provider":"claudeAgent","model":"opus"},{"provider":"antigravity","model":"gem"}]}')"
check "reserve reviewer after escalation" '[ "$(jq -r .model <<< "$out")" = reserve ]'
out="$(resolve_target review '{"writers":[{"provider":"claudeAgent","model":"opus"},{"provider":"antigravity","model":"gem"},{"provider":"claudeAgent","model":"reserve"}]}')"; rc=$?
check "reserve writer excluded on both providers" '[ "$rc" = 1 ] && [ "$out" = null ]'
check "review-only reserve never implements" 'jq -e "[.delegates.implement[], .delegates.fallback[]] | all(.model != \"reserve\")" "$config" >/dev/null'

jq '.providers[] |= if .providerInstanceId=="claudeAgent" then .canRunCrossProviderChildTask=false else . end' "$T3_CAPABILITIES_FILE" > "$T/active.json"
check "cross-provider constraint honored" '[ "$(resolve_target implement | jq -r .model)" = gem ]'
cp "$T3_CAPABILITIES_FILE" "$T/active.json"
bash "$S/set-delegate.sh" "$d" mechanical codex small >/dev/null
bash "$S/set-delegate.sh" "$d" mechanical --add claudeAgent opus >/dev/null
check "prefer another provider" '[ "$(resolve_target mechanical | jq -r .model)" = opus ]'
jq '.policy.preferDifferentProvider=false' "$config" > "$d/new" && mv "$d/new" "$config"
check "same provider allowed with different model" '[ "$(resolve_target mechanical | jq -r .model)" = small ]'
echo '{"codexModel":"gpt"}' > "$config"
out="$(resolve_target implement)"; rc=$?
check "self-only legacy configuration has no eligible delegate" '[ "$rc" = 1 ] && [ "$out" = null ]'
bash "$S/set-delegate.sh" "$d" implement --add claudeAgent opus >/dev/null
check "adding a legacy implementation preserves the original target" 'jq -e ".codexModel == null and .delegates.implement[0].model == \"gpt\" and .delegates.implement[1].model == \"opus\"" "$config" >/dev/null'
check "unknown identity stops selection" '! echo "{}" | bash "$resolver" "$d" implement >/dev/null 2>&1'
check "unknown role stops selection" '! resolve_target owner >/dev/null 2>&1'
check "standalone protocol has review and child instructions" 'grep -q "ACCEPT, CORRECT or BLOCKED" "$d/.agents/orchestration.md" && [ "$(grep -c "^You are a delegated child" "$d/.agents/orchestration.md")" = 2 ] && ! grep -q "clientRequestId" "$d/AGENTS.md"'

# Migrate an intact 1.x project using the same checksum format as setup.sh.
d="$(new upgrade)"
mkdir "$d/.claude"
echo '{"codexModel":"small","tools":["customtool"]}' > "$d/.claude/init-project.json"
echo '{"maxIssues":4}' > "$d/.claude/night-factory.json"
echo '{"members":[]}' > "$d/.claude/council.json"
old='# Orquestación Claude → Codex'
hash="$(printf '%s\n' "$old" | { if command -v shasum >/dev/null; then shasum -a 256; else sha256sum; fi; } | cut -c1-12)"
printf '@AGENTS.md\n# Before\n<!-- BEGIN:t3-codex-orchestration -->\n%s\n<!-- END:t3-codex-orchestration sha=%s -->\n# After\n' "$old" "$hash" > "$d/CLAUDE.md"
echo '# Project notes' > "$d/AGENTS.md"
out="$(bash "$S/setup.sh" "$d" --dry-run --no-install --no-trust)"
check "migration preview writes nothing" '[ ! -e "$d/.agents" ] && grep -q "STATUS:changed:AGENTS.md" <<< "$out" && grep -q "t3-codex" "$d/CLAUDE.md"' "$out"
out="$(bash "$S/setup.sh" "$d" --update)"
check "upgrade preserves notes, language and one import" 'grep -q "^# Project notes" "$d/AGENTS.md" && grep -q "^# Orquestación en T3" "$d/AGENTS.md" && [ "$(cat "$d/CLAUDE.md")" = "$(printf "@AGENTS.md\n# Before\n# After")" ]' "$out"
check "upgrade copies all config without deleting originals" 'cmp "$d/.claude/init-project.json" "$d/.agents/config.json" && cmp "$d/.claude/night-factory.json" "$d/.agents/night-factory.json" && cmp "$d/.claude/council.json" "$d/.agents/council.json"'
echo '{"tools":["newtool"]}' > "$d/.agents/config.json"
out="$(bash "$S/setup.sh" "$d" --update)"
check "upgrade is repeatable, neutral config wins" '! grep -q STATUS:changed <<< "$out" && grep -q newtool "$d/.agents/config.json" && bash "$S/doctor.sh" "$d" | grep -q newtool' "$out"
echo '# custom note' >> "$d/.agents/orchestration.md"
out="$(bash "$S/setup.sh" "$d" --update)"
check "custom protocol not overwritten" 'grep -q STATUS:blocked <<< "$out" && grep -q "custom note" "$d/.agents/orchestration.md"'
d="$(new external-link)"; ln -s "$T" "$d/.agents"
out="$(bash "$S/setup.sh" "$d" --no-install)"
check "symlinked config directory blocked before writes" 'grep -q STATUS:blocked <<< "$out" && [ ! -e "$d/CLAUDE.md" ] && [ ! -e "$d/.claude" ]'
d="$(new bad-legacy)"; mkdir "$d/.claude"; echo broken > "$d/.claude/init-project.json"
out="$(bash "$S/setup.sh" "$d" --no-install 2>/dev/null)"
check "invalid legacy JSON cannot be shadowed" 'grep -q STATUS:blocked:config_invalid <<< "$out" && [ ! -e "$d/.agents" ]'
d="$(new neutral-profile)"
jq 'del(.providers[0]) | .inheritedProviderInstanceId="claudeAgent" | .inheritedModel="opus"' "$T3_CAPABILITIES_FILE" > "$T/no-codex.json"
mkdir "$T/no-provider-home"
out="$(HOME="$T/no-provider-home" PATH="$T/noclaude-bin" bash "$S/setup.sh" "$d" --capabilities "$T/no-codex.json")"
check "T3 without Codex or Claude CLI supports orchestration" 'grep -q "Profile: orchestrated" <<< "$out" && ! grep -q "Plugins:.*codex" <<< "$out" && [ -s "$d/.agents/resolve-delegate.sh" ] && [ ! -e "$T/no-provider-home/.codex" ]' "$out"
d="$(new nondelegating)"
echo '{"providers":[{"canRunChildTask":false}]}' > "$T/no-child.json"
out="$(bash "$S/setup.sh" "$d" --capabilities "$T/no-child.json" --no-install)"
check "no T3 child capability selects base" 'grep -q "Profile: base" <<< "$out" && [ ! -e "$d/.agents/orchestration.md" ]'
d="$(new install-home)"
HOME="$d" bash "$REPO/install.sh" --target all --link >/dev/null
check "all three skill roots receive links" '[ -L "$d/.claude/skills/delegate" ] && [ -L "$d/.agents/skills/init-project" ] && [ -L "$d/.gemini/config/skills/night-factory" ]'
check "installer rejects collision" '! HOME="$d" bash "$REPO/install.sh" --target all >/dev/null 2>&1'
HOME="$d" bash "$REPO/install.sh" --target codex --force >/dev/null
check "copied skill includes its standalone resolver" '[ -f "$d/.agents/skills/init-project/scripts/resolve-delegate.sh" ] && [ ! -L "$d/.agents/skills/init-project" ]'
check "unknown installation target refused" '! HOME="$d" bash "$REPO/install.sh" --target bad >/dev/null 2>&1'

d="$(new reverse-import)"
echo '@CLAUDE.md' > "$d/AGENTS.md"
out="$(bash "$S/setup.sh" "$d" --no-install)"
check "no recursive imports" 'grep -q STATUS:blocked <<< "$out" && [ ! -e "$d/CLAUDE.md" ]'
d="$(new invalid-catalog)"; echo '{}' > "$T/bad-catalog"
check "invalid catalog never pins a base profile" '! bash "$S/setup.sh" "$d" --capabilities "$T/bad-catalog" --no-install 2>/dev/null && [ ! -e "$d/AGENTS.md" ]'
d="$(new review-policy)"
mkdir "$d/.agents"
echo '{"delegates":{"implement":{"provider":"codex","model":"gpt"},"review":{"provider":"claudeAgent","model":"opus"}},"policy":{"excludeOrchestrator":false,"excludeImplementerFromReview":false}}' > "$d/.agents/config.json"
check "review requires writer history" '! resolve_target review >/dev/null 2>&1'
check "explicit policy can allow same-model work" '[ "$(resolve_target implement | jq -r .model)" = gpt ]'
out="$(resolve_target review '{"writers":[{"provider":"claudeAgent","model":"opus"}]}')"
check "explicit policy can allow a non-independent review" '[ "$(jq -r .model <<< "$out")" = opus ]'
d="$(new nf-legacy)"
mkdir "$d/.claude"
echo '{"maxIssues":6,"merge":{"enabled":false}}' > "$d/.claude/night-factory.json"
out="$(bash "$N" "$d" --no-labels --no-triage)"
check "night setup preserves legacy restrictions" 'grep -q STATUS:merge:off <<< "$out" && jq -e ".maxIssues==6 and .merge.enabled==false" "$d/.agents/night-factory.json" >/dev/null && [ -f "$d/.claude/night-factory.json" ]'
