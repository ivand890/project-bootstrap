#!/usr/bin/env bash
# Usage: resolve-delegate.sh <project-dir|config.json> <role> [context-json] < capabilities.json
# Read only. stdout is one T3 target or null (exit 1). Invalid input stops resolution.
set -euo pipefail
config="${1:?missing project or config file}"
role="${2:?missing role}"
context="${3:-}"
if [ -d "$config" ]; then
  root="$config"
  config="$root/.agents/config.json"
  [ -e "$config" ] || [ -L "$config" ] || config="$root/.claude/init-project.json"
  [ -e "$config" ] || [ -L "$config" ] || config="$root/.claude/init-proyecto.json"
fi
[ -f "$config" ] && [ ! -L "$config" ] || { echo 'Missing delegation config' >&2; exit 2; }
[ -n "$context" ] || context='{}'
jq -ces --slurpfile cfg "$config" --arg role "$role" --argjson ctx "$context" '
  def object: length == 1 and (.[0] | type == "object");
  def id: type == "string" and test("^[a-zA-Z0-9._:/-]+\\z");
  def target: type == "object" and (.provider | id) and (.model | id);
  def list: if type == "array" then . else [.] end;
  def require(ok; msg): if ok then . else error(msg) end;

  require(object and ($cfg | object); "Expected one capabilities object and one config object")
  | .[0] as $caps | $cfg[0] as $c
  | $caps.inheritedProviderInstanceId as $host | $caps.inheritedModel as $self
  | require(($host | id) and ($self | id) and ($caps.providers | type == "array"); "Missing T3 identity or catalog")
  | require($role | IN("implement","mechanical","review","fallback"); "Unknown role")
  | ({excludeOrchestrator:true, excludeImplementerFromReview:true, preferDifferentProvider:true}
     + ($c.policy // {})) as $policy
  | require(all($policy[]; type == "boolean"); "Invalid policy")
  | ($role == "review" or ($role == "fallback" and $ctx.forRole == "review")) as $review
  | require(($ctx | type == "object") and (($review | not) or ($ctx.writers | type == "array"));
            "Review needs an explicit writers array")
  | ($ctx.writers // []) as $writers | ($ctx.unavailable // []) as $down
  | require(($writers | type == "array" and all(.[]; target)) and
            ($down | type == "array" and all(.[]; id)); "Invalid history")
  | require($role != "fallback" or ($ctx.replaces | target); "Fallback needs replaces")
  | require($ctx.reason == null or ($ctx.reason | IN("outage","escalation","race")); "Unknown replacement reason")
  | ($c.delegates // {}) as $roles
  | ($roles.implement // (if $c.codexModel then {provider:"codex",model:$c.codexModel} else [] end)) as $impl
  | ($roles[$role] // (if $role == "fallback" then [] else $impl end) | list) as $choices
  | [$choices[] | select(target) | . as $t
    | select(($down | index($t.provider)) == null)
    | select(any($caps.providers[];
        .providerInstanceId == $t.provider and .canRunChildTask == true and
        (.providerInstanceId == $host or .canRunCrossProviderChildTask != false) and
        any(.models[]?; .id == $t.model)))
    | select(($policy.excludeOrchestrator | not) or .model != $self)
    | select(($review | not) or ($policy.excludeImplementerFromReview | not)
             or all($writers[]; .model != $t.model))
    | select($role != "fallback" or
        (if $ctx.reason == "outage" then .provider != $ctx.replaces.provider
         else .model != $ctx.replaces.model end))
    | {providerInstanceId:.provider, model:.model}] as $eligible
  | ([$host] + (if $review then [$writers[].provider]
                elif $role == "fallback" then [$ctx.replaces.provider] else [] end)) as $used
  | if $policy.preferDifferentProvider then
      ([$eligible[] | select(.providerInstanceId as $p | ($used | index($p)) == null)][0] // $eligible[0])
    else $eligible[0] end
'
