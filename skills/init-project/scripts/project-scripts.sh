#!/usr/bin/env bash
# Prints (JSON) the project scripts for <dir>: install, dev, test, typecheck, lint, build.
# A versioned t3.json with scripts wins over detection. Install runs on every new worktree
# with async:false; otherwise T3 starts the agent while dependencies are still installing.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
DIR="${1:?Usage: project-scripts.sh <dir>}"
FILE="$DIR/t3.json"

if [ -f "$FILE" ] && jq -e '(.scripts // []) | length > 0' "$FILE" >/dev/null 2>&1; then
  jq -c '[.scripts[] | . as $s |
    {id: (if .runOnWorktreeCreate then "install" else (.name | ascii_downcase | gsub("[^a-z0-9]+"; "-") | gsub("^-|-$"; "") | if . == "tests" then "test" else . end) end), name, command,
     icon: (.icon // "play"), runOnWorktreeCreate: (.runOnWorktreeCreate // false)}
    + ($s | with_entries(select(.key | IN("runOnSettle", "async", "previewUrl", "autoOpenPreview"))))
    | if .runOnWorktreeCreate and (has("async") | not) then .async = false else . end]' "$FILE"
  exit 0
fi

cmd_install=""; cmd_dev=""; cmd_test=""; cmd_typecheck=""; cmd_lint=""; cmd_build=""; port=""

add() { # kind dir command
  local var="cmd_$1" dir="$2" cmd="$3" cur
  [ -n "$cmd" ] || return 0
  [ "$dir" = "." ] || cmd="(cd $(printf '%q' "$dir") && $cmd)"
  cur="${!var}"
  printf -v "$var" '%s' "${cur:+$cur && }$cmd"
}

add_dev() { # dir command [port]
  [ -z "$cmd_dev" ] || return 0
  add dev "$1" "$2"
  port="${3:-}"
}

python_manifests_mention() { # dir name
  grep -qsE "(^|[^[:alnum:]_-])$2([^[:alnum:]_-]|\$)" "$1/pyproject.toml" "$1"/requirements*.txt "$1/Pipfile" "$1/setup.py" "$1/setup.cfg"
}

node_commands() { # rel dir
  local rel="$1" d="$2" pm install scripts s
  pm="$(node_pm "$d")"
  case "$pm" in
    pnpm) install="pnpm install --frozen-lockfile" ;;
    bun) install="bun install --frozen-lockfile" ;;
    yarn)
      # --immutable only exists from Yarn 2 on; classic ignores it and may rewrite the lockfile.
      if [ -f "$d/.yarnrc.yml" ] || jq -e '(.packageManager // "") | test("^yarn@([2-9]|[1-9][0-9])")' "$d/package.json" >/dev/null 2>&1; then
        install="yarn install --immutable"
      else
        install="yarn install --frozen-lockfile"
      fi ;;
    *) if [ -f "$d/package-lock.json" ]; then install="npm ci"; else install="npm install"; fi ;;
  esac
  add install "$rel" "$install"
  scripts="$(jq -r '(.scripts // {}) | keys[]' "$d/package.json" 2>/dev/null || true)"
  for s in test typecheck lint build; do
    # Always "run": `bun test` starts Bun's own runner instead of the package.json script.
    if grep -qxF "$s" <<< "$scripts"; then add "$s" "$rel" "$pm run $s"; fi
  done
  if grep -qxF dev <<< "$scripts"; then
    add_dev "$rel" "$pm run dev" "$(jq -r '
      ((.dependencies // {}) + (.devDependencies // {})) as $d |
      (first((.scripts.dev // "") | capture("(--port[ =]|-p )(?<p>[0-9]+)")).p //
       (if $d.next or $d.nuxt then "3000" elif $d.astro then "4321"
        elif $d.vite or $d["@sveltejs/kit"] then "5173" else "" end))' "$d/package.json")"
  fi
}

python_commands() { # rel dir
  local rel="$1" d="$2" run
  case "$(python_mgr "$d")" in
    uv) run="uv run"; if [ -f "$d/uv.lock" ]; then add install "$rel" "uv sync --frozen"; else add install "$rel" "uv sync"; fi ;;
    poetry) run="poetry run"; add install "$rel" "poetry install --no-interaction" ;;
    pdm) run="pdm run"; if [ -f "$d/pdm.lock" ]; then add install "$rel" "pdm install --frozen-lockfile"; else add install "$rel" "pdm install"; fi ;;
    pipenv) run="pipenv run"; if [ -f "$d/Pipfile.lock" ]; then add install "$rel" "pipenv sync --dev"; else add install "$rel" "pipenv install --dev"; fi ;;
    *)
      run=".venv/bin/python -m"
      if [ -f "$d/requirements.txt" ]; then
        add install "$rel" "python3 -m venv .venv && .venv/bin/pip install -r requirements.txt"
      else
        add install "$rel" "python3 -m venv .venv && .venv/bin/pip install -e ."
      fi ;;
  esac
  if python_manifests_mention "$d" pytest || [ -f "$d/pytest.ini" ] || [ -f "$d/conftest.py" ]; then
    add test "$rel" "$run pytest"
  elif [ -d "$d/tests" ]; then
    add test "$rel" "$run unittest discover -s tests"
  fi
  if python_manifests_mention "$d" ruff; then add lint "$rel" "$run ruff check ."; fi
  if python_manifests_mention "$d" mypy; then add typecheck "$rel" "$run mypy ."
  elif python_manifests_mention "$d" pyright; then add typecheck "$rel" "$run pyright"; fi
  if [ -f "$d/manage.py" ]; then
    case "$run" in
      .venv/*) add_dev "$rel" ".venv/bin/python manage.py runserver" 8000 ;;
      *) add_dev "$rel" "$run python manage.py runserver" 8000 ;;
    esac
  fi
}

eco_commands() { # rel ecosystem
  local rel="$1" eco="$2" d="$DIR/$1" g m
  case "$eco" in
    node) node_commands "$rel" "$d" ;;
    python) python_commands "$rel" "$d" ;;
    deno)
      add install "$rel" "deno install"; add test "$rel" "deno test"; add lint "$rel" "deno lint"
      if grep -qs '"dev"' "$d/deno.json" "$d/deno.jsonc"; then add_dev "$rel" "deno task dev"; fi ;;
    rust)
      add install "$rel" "cargo fetch"; add test "$rel" "cargo test"
      add lint "$rel" "cargo clippy --all-targets"; add typecheck "$rel" "cargo check --all-targets"
      add build "$rel" "cargo build"
      if [ -f "$d/src/main.rs" ]; then add_dev "$rel" "cargo run"; fi ;;
    go)
      add install "$rel" "go mod download"; add test "$rel" "go test ./..."
      add lint "$rel" "go vet ./..."; add build "$rel" "go build ./..."
      if [ -f "$d/main.go" ]; then add_dev "$rel" "go run ."; fi ;;
    ruby)
      add install "$rel" "bundle install"
      if [ -d "$d/spec" ]; then add test "$rel" "bundle exec rspec"
      elif [ -f "$d/Rakefile" ]; then add test "$rel" "bundle exec rake test"; fi
      if grep -qs rubocop "$d/Gemfile"; then add lint "$rel" "bundle exec rubocop"; fi
      if [ -x "$d/bin/rails" ]; then add_dev "$rel" "bin/rails server" 3000; fi ;;
    php)
      add install "$rel" "composer install --no-interaction"
      if [ -f "$d/artisan" ]; then add test "$rel" "php artisan test"; add_dev "$rel" "php artisan serve" 8000
      elif [ -f "$d/phpunit.xml" ] || [ -f "$d/phpunit.xml.dist" ]; then add test "$rel" "vendor/bin/phpunit"
      elif jq -e '.scripts.test' "$d/composer.json" >/dev/null 2>&1; then add test "$rel" "composer test"; fi ;;
    gradle)
      g=gradle; [ -f "$d/gradlew" ] && g=./gradlew
      add install "$rel" "$g --quiet dependencies"; add test "$rel" "$g test"; add build "$rel" "$g build -x test" ;;
    maven)
      m=mvn; [ -f "$d/mvnw" ] && m=./mvnw
      add install "$rel" "$m -B -q dependency:resolve"; add test "$rel" "$m -B test"; add build "$rel" "$m -B -DskipTests package" ;;
    dotnet) add install "$rel" "dotnet restore"; add test "$rel" "dotnet test"; add build "$rel" "dotnet build" ;;
    swift) add install "$rel" "swift package resolve"; add test "$rel" "swift test"; add build "$rel" "swift build" ;;
    elixir)
      add install "$rel" "mix deps.get"; add test "$rel" "mix test"; add lint "$rel" "mix format --check-formatted"
      if grep -qs ':phoenix' "$d/mix.exs"; then add_dev "$rel" "mix phx.server" 4000; fi ;;
    dart)
      g=dart; grep -qs 'sdk: *flutter' "$d/pubspec.yaml" && g=flutter
      add install "$rel" "$g pub get"; add test "$rel" "$g test"; add lint "$rel" "$g analyze" ;;
  esac
}

while IFS= read -r line; do
  [ -n "$line" ] || continue
  eco="${line##* }"
  rel="${line% *}"
  eco_commands "$rel" "$eco"
done < <(project_ecosystems "$DIR")

# A root Makefile or justfile fills what the ecosystems left empty. A target called
# "install" is skipped on purpose: it often installs system-wide.
task_runner_fill() { # var targets...
  local var="cmd_$1" t; shift
  [ -z "${!var}" ] || return 0
  for t in "$@"; do
    if [ -f "$DIR/Makefile" ] && grep -qE "^$t:" "$DIR/Makefile"; then printf -v "$var" 'make %s' "$t"; return 0; fi
    if [ -f "$DIR/justfile" ] && grep -qE "^$t( .*)?:" "$DIR/justfile"; then printf -v "$var" 'just %s' "$t"; return 0; fi
  done
}
task_runner_fill install setup bootstrap deps
task_runner_fill dev dev run serve start
task_runner_fill test test tests check
task_runner_fill typecheck typecheck types
task_runner_fill lint lint
task_runner_fill build build

{
  [ -z "$cmd_install" ] || jq -cn --arg c "$cmd_install" '{id: "install", name: "Install dependencies", command: $c, icon: "configure", runOnWorktreeCreate: true, async: false}'
  [ -z "$cmd_dev" ] || jq -cn --arg c "$cmd_dev" --arg p "$port" '{id: "dev", name: "Dev", command: $c, icon: "play", runOnWorktreeCreate: false} + (if $p != "" then {previewUrl: "http://localhost:\($p)"} else {} end)'
  [ -z "$cmd_test" ] || jq -cn --arg c "$cmd_test" '{id: "test", name: "Tests", command: $c, icon: "test", runOnWorktreeCreate: false}'
  [ -z "$cmd_typecheck" ] || jq -cn --arg c "$cmd_typecheck" '{id: "typecheck", name: "Typecheck", command: $c, icon: "build", runOnWorktreeCreate: false}'
  [ -z "$cmd_lint" ] || jq -cn --arg c "$cmd_lint" '{id: "lint", name: "Lint", command: $c, icon: "lint", runOnWorktreeCreate: false}'
  [ -z "$cmd_build" ] || jq -cn --arg c "$cmd_build" '{id: "build", name: "Build", command: $c, icon: "build", runOnWorktreeCreate: false}'
} | jq -cs .
