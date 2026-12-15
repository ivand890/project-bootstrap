#!/usr/bin/env bash
# Decides, without a model, whether a scheduled night-factory job has anything to do.
# Read only: it fetches origin and reads issues; it changes no label, comment or file.
# Standalone on purpose (no lib.sh): it must also run from a copy outside the plugin.
# Usage: gate.sh <dir> run
#        gate.sh <dir> triage|answers --authors a,b [--seen JSON]
#
# Exit 0: one JSON line on stdout, {decision: "open"|"skip", reason, issues, counts, seen}.
#   issues  numbers the job should look at first; a hint, never titles or text (untrusted)
#   seen    memory to pass back as --seen next time. Keep it after a "skip", or once the job
#           of an "open" has finished; drop it when the job failed, so the work is offered again.
# Exit 1: it could not tell (network, gh, config). The caller must not read that as "skip".
# Exit 2: wrong usage.
set -euo pipefail

USAGE="Usage: gate.sh <dir> run | gate.sh <dir> triage|answers --authors a,b [--seen JSON]"
FULL_PASS_SECONDS=561600 # 6.5 days: weekly, with room for a run that starts a little early
OPEN_LIMIT=1000; LABEL_LIMIT=200
die() { echo "gate: $1" >&2; exit "${2:-1}"; }

[ $# -ge 2 ] || die "$USAGE" 2
DIR="$1"; JOB="$2"; shift 2
AUTHORS=""; SEEN=""
while [ $# -gt 0 ]; do
  case "$1" in
    --authors) AUTHORS="${2:?--authors needs a value}"; shift 2 ;;
    --seen) [ $# -ge 2 ] || die "--seen needs a value" 2; SEEN="$2"; shift 2 ;;
    *) die "unknown option: $1" 2 ;;
  esac
done
case "$JOB" in run|triage|answers) ;; *) die "$USAGE" 2 ;; esac
[ -d "$DIR" ] || die "not a directory: $DIR" 2
if [ "$JOB" != run ] && ! printf '%s' "$AUTHORS" | grep -qE '^[A-Za-z0-9-]{1,39}(,[A-Za-z0-9-]{1,39})*$'; then
  die "$JOB needs --authors (GitHub logins separated by commas)" 2
fi
command -v jq >/dev/null || die "jq is not installed"
command -v gh >/dev/null || die "gh is not installed"
cd "$DIR"

# --- Config, from the default branch on origin like the job itself ----------------
export GIT_TERMINAL_PROMPT=0 GH_PROMPT_DISABLED=1
git fetch -q origin || die "git fetch origin failed"
ref="$(git symbolic-ref -q refs/remotes/origin/HEAD 2>/dev/null || true)"
if [ -z "$ref" ] || ! git rev-parse -q --verify "$ref" >/dev/null 2>&1; then
  ref=""
  for b in main master; do
    if git rev-parse -q --verify "refs/remotes/origin/$b" >/dev/null 2>&1; then ref="refs/remotes/origin/$b"; break; fi
  done
fi
[ -n "$ref" ] || die "no default branch found on origin"
file=""
for f in .agents/night-factory.json .claude/night-factory.json; do
  if git cat-file -e "$ref:$f" 2>/dev/null; then file="$f"; break; fi
done
[ -n "$file" ] || die "no night-factory.json on $ref"
config="$(git show "$ref:$file" | jq -ces '
  def is_label: type == "string" and test("^[A-Za-z0-9][A-Za-z0-9 ._-]{0,49}$");
  if length == 1 and (.[0] | type) == "object" then .[0] else error("not an object") end
  | if (.labels | type) == "object" and all(.labels.queue, .labels.pr, .labels.blocked, .labels.question; is_label)
    then . else error("labels") end
  # Match setup.sh defaults for missing fields and reject invalid overrides.
  | {triage: {enabled: true, maxIssues: 20}} * .
  | if (.triage.enabled | type) == "boolean"
       and (.triage.maxIssues | type == "number" and . == floor and . >= 1 and . <= 100)
    then {labels, triage} else error("triage") end' 2>/dev/null)" \
  || die "invalid $file on $ref"
label() { jq -r --arg k "$1" '.labels[$k]' <<< "$config"; }

issues() { # limit, fields, extra gh arguments
  local limit="$1" fields="$2" out; shift 2
  out="$(gh issue list --state open --limit "$limit" --json "$fields" "$@")" || return 1
  jq -ce 'if type == "array" then . else error("not a list") end' <<< "$out" 2>/dev/null
}

if [ "$JOB" = run ]; then
  queue="$(issues "$LABEL_LIMIT" number --label "$(label queue)")" || die "gh could not list the queue"
  jq -cn --argjson q "$queue" '($q | map(.number) | sort) as $n | {
    decision: (if $n == [] then "skip" else "open" end),
    reason: (if $n == [] then "queue empty" else "\($n | length) in the queue" end),
    issues: $n, counts: {queued: ($n | length)}, seen: null}'
  exit 0
fi

if [ "$(jq '.triage.enabled' <<< "$config")" != true ]; then
  jq -cn '{decision: "skip", reason: "triage is off in the config", issues: [], counts: {}, seen: null}'
  exit 0
fi

# --- Triage and answers -----------------------------------------------------------
# An issue counts again only when it changed since the job last looked at it: the triage
# leaves some issues alone on purpose, and reading them every day finds nothing new.
questions="$(issues "$LABEL_LIMIT" number,updatedAt,comments --label "$(label question)")" || die "gh could not list the questions"
open='[]'
if [ "$JOB" = triage ]; then
  open="$(issues "$OPEN_LIMIT" number,author,labels,updatedAt)" || die "gh could not list the open issues"
  # The job queries candidates oldest first. A capped list of all open issues can
  # miss them and make older issues look closed. Leave the previous memory intact.
  if [ "$(jq length <<< "$open")" -ge "$OPEN_LIMIT" ]; then
    jq -cn --argjson n "$OPEN_LIMIT" '{decision: "open", reason: "open issue limit reached", issues: [], counts: {fetched: $n}, seen: null}'
    exit 0
  fi
fi
seen="$(jq -ces 'if length == 1 and (.[0] | type) == "object" and .[0].v == 1 then .[0] else error("seen") end' <<< "$SEEN" 2>/dev/null || echo null)"

# Issue data goes in through files: it can be larger than an argument may be.
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
printf '%s' "$questions" > "$tmp/questions"; printf '%s' "$open" > "$tmp/open"; printf '%s' "$seen" > "$tmp/seen"
jq -cn --arg job "$JOB" --arg authors "$AUTHORS" --argjson config "$config" --argjson full_every "$FULL_PASS_SECONDS" \
  --slurpfile q "$tmp/questions" --slurpfile o "$tmp/open" --slurpfile s "$tmp/seen" '
  def stamps: map({key: (.number | tostring), value: .updatedAt}) | from_entries;
  ($authors | ascii_downcase | split(",")) as $named
  | def named: (.author.login // "" | ascii_downcase) as $l | any($named[]; . == $l);
  def marked: (.body // "") | startswith("<!-- night-factory -->");
  # gh returns the first 100 comments: past that the last answer may be missing, so assume one.
  def has_answer: .comments as $c
    | ($c | length) >= 100
      or ((($c | map(marked) | rindex(true)) // -1) as $last | any($c[$last + 1:][]; (marked | not) and named));
  ($s[0] // {}) as $seen
  | ($q[0] | map(select(has_answer))) as $answered
  | ($answered | map(select($seen.answered[.number | tostring] != .updatedAt)) | sort_by(.number)) as $new_answers
  | $config.triage.maxIssues as $max
  # What does not fit in one run stays out of "seen", so it is due again next time.
  | if $job == "answers" then {
      decision: (if $new_answers == [] then "skip" else "open" end),
      reason: (if $new_answers == [] then "no new answers" else "\($new_answers | length) answered" end),
      issues: ($new_answers[:$max] | map(.number)),
      counts: {questions: ($q[0] | length), answered: ($new_answers | length)},
      seen: {v: 1, answered: ($answered - $new_answers[$max:] | stamps)}}
    else
      ($config.labels | map_values(ascii_downcase)) as $factory
      | def names: [.labels[].name | ascii_downcase];
      ($o[0] | map(select(names as $n | any($factory[]; . as $f | any($n[]; . == $f)) | not))) as $unlabelled
      | ($unlabelled | map(select(named)) | sort_by(.number)) as $candidates
      | (($unlabelled | length) - ($candidates | length)) as $others
      | ($o[0] | map(select(any(names[]; . == $factory.blocked))) | length) as $blocked
      | ($o[0] | map(.number)) as $open
      | (now | floor) as $now
      | (($seen.fullAt // 0) + $full_every <= $now) as $full
      | (($seen.open // []) - $open) as $closed
      | ($candidates | map(select($seen.candidates[.number | tostring] != .updatedAt))) as $changed
      # A closed issue may be what another one was waiting for, so every candidate is due again.
      | (if $full or $closed != [] then $candidates else $changed end) as $due
      | (if $full then $answered | sort_by(.number) else $new_answers end) as $answers
      | ($due[:([$max - ($answers | length), 0] | max)]) as $now_read
      | ($answers != [] or $due != [] or ($full and ($others + $blocked) > 0)) as $go
      | {
        decision: (if $go then "open" else "skip" end),
        reason: (if $go | not then "nothing new"
          elif $full then "full pass"
          else [(if $answers != [] then "\($answers | length) answered" else empty end),
                (if $changed != [] then "\($changed | length) new or changed" else empty end),
                (if $closed != [] and $due != [] then "\($closed | length) closed since the last pass" else empty end)] | join(", ") end),
        issues: (($answers[:$max] + $now_read) | map(.number)),
        counts: {candidates: ($candidates | length), due: ($due | length), answered: ($answers | length), others: $others, blocked: $blocked},
        seen: {v: 1, fullAt: (if $full then $now else $seen.fullAt end), open: $open,
          answered: ($answered - $answers[$max:] | stamps),
          candidates: ($candidates - ($due - $now_read) | stamps)}}
    end'
