# project-bootstrap

[Español](README.es.md)

Prepare a repository for AI agents. In [T3 Code](https://t3.codes), the active main thread plans and verifies changes. Switch between Claude, Codex and Antigravity without rewriting project settings.

```
> /init-project

| Profile     | base                                             |
| Plugins     | stripe, playwright                               |
| Permissions | deny reading .env files; ask before real Stripe calls |
| AGENTS.md   | guardrails block added, your content kept        |
| Scripts     | install, dev, test, typecheck, lint, build       |
```

## Install

Requires Bash, Git and [jq](https://jqlang.org) on macOS, Linux or WSL. From a clone of this repository, install skills for one or more agents.

```bash
./install.sh --target all --link
```

Options for `--target` • `claude` (`~/.claude/skills`), [`codex`](https://developers.openai.com/codex/skills/) (`~/.agents/skills`), [`antigravity`](https://antigravity.google/docs/skills/) (`~/.gemini/config/skills`), `all`.

The default copies skills for Claude. With `--link` they follow changes in this checkout. Ask your agent to run `init-project`. For the Claude SessionStart hook, use the Claude Code plugin instead of plain Claude skills.

```bash
claude plugin marketplace add ivand890/project-bootstrap
claude plugin install project-bootstrap@project-bootstrap
```

Then run `/project-bootstrap:init-project` inside a project, or ask the main thread to "set up this project for agents".

Claude Code permissions and the hook apply only in Claude. Other agents use their own sandbox and approvals. Run `bash skills/init-project/scripts/doctor.sh <path>` from this repository for a manual check.

To get a new version of the plugin, run `claude plugin marketplace update project-bootstrap` and `claude plugin update project-bootstrap@project-bootstrap`. For plain skills, run `git pull` in the clone; without `--link`, also run `./install.sh` again with the same `--target` and `--force`. Then run `init-project --update` to refresh the projects you already set up.

## What it does

| Step | Result |
|---|---|
| **Detects the stack** | Reads manifests at the root and in monorepo folders, for every ecosystem below. A nested project gets its own commands unless the root declares it as a workspace member |
| **Installs plugins** | Project scope. Common services are automatic; language servers and the rest are suggested |
| **Writes permissions** | Merged into `.claude/settings.json`: denies `.env`, `.env.local`, `.env.*.local` and the usual stage files (`.env.development`, `.env.test`, `.env.staging`, `.env.production`, …), asks before deploys, migrations and billing actions |
| **Adds guardrails** | A managed block in `AGENTS.md`, written through symlinks, your content untouched |
| **Generates scripts** | Install, dev, test, typecheck, lint and build commands, for you or for T3 Code |

### Profiles

- **`base`** shares project limits in `AGENTS.md`. `CLAUDE.md` imports it and keeps your notes.
- **`orchestrated`** adds a short block directing the main thread to `.agents/orchestration.md`. The complete protocol and `.agents/resolve-delegate.sh` travel with the project. Children follow their brief and never delegate again.

The skill selects `orchestrated` when T3 offers delegation to an enabled provider. For direct script use, supply `--capabilities <file>` with the JSON result of `orchestrator_capabilities` or select `--profile orchestrated`. Otherwise fresh projects use `base`. Existing profiles are preserved. When Codex is installed the orchestrated profile registers project trust unless you pass `--no-trust`.

### Migrating from 1.x

Preview a single repository with `bash skills/init-project/scripts/setup.sh <path> --update --dry-run` and omit `--dry-run` to apply. Setup moves an intact block to `AGENTS.md` and copies legacy project JSON from `.claude/` to `.agents/`, keeping the originals. `init-project.json` becomes `config.json`. Neutral files take precedence. Manual edits, broken markers or unmanaged protocol files stop migration. Review the diff and commit the shared files.

### Supported stacks

| Ecosystem | Detected through | Install command |
|---|---|---|
| JavaScript / TypeScript | `package.json`, `packageManager`, lockfiles | npm, pnpm, Yarn (classic and modern), Bun |
| Deno | `deno.json`, `deno.jsonc` | `deno install` |
| Python | `pyproject.toml`, `requirements.txt`, `Pipfile`, `setup.py` | uv, Poetry, PDM, Pipenv, pip + venv |
| Rust | `Cargo.toml` | `cargo fetch` |
| Go | `go.mod` | `go mod download` |
| Ruby | `Gemfile` | `bundle install` |
| PHP | `composer.json` | `composer install` |
| Java / Kotlin | `gradlew`, `build.gradle(.kts)`, `pom.xml` | Gradle, Maven |
| .NET | `*.sln`, `*.csproj`, `*.fsproj` | `dotnet restore` |
| Swift | `Package.swift` | `swift package resolve` |
| Elixir | `mix.exs` | `mix deps.get` |
| Dart / Flutter | `pubspec.yaml` | `dart pub get`, `flutter pub get` |
| Anything else | `Makefile`, `justfile` | `setup`, `bootstrap` or `deps` targets |

Integrations:
- **Automatic:** Supabase, Stripe, Vercel, Convex, Playwright.
- **Suggested:** Terraform, Cloudflare, Firebase, Prisma, Expo, Sentry and language servers. Their permissions and limits apply on detection; the plugin installs with `--with <id>`.

## Options

| Option | Effect |
|---|---|
| `--with a,b` / `--without a,b` | Add or skip integrations. `--with` also takes any plugin id (`name@marketplace`). `--without` sets a plugin enabled by an earlier run to `false`; its permission rules stay |
| `--profile auto\|orchestrated\|base` | Choose the profile |
| `--lang en\|es` | Language of the `AGENTS.md` block. Default: the existing block, then config, then your locale |
| `--no-trust` | Do not touch Codex trust |
| `--dry-run` | Show the plan and write nothing |
| `--force` | Replace a block you edited by hand |
| `--yes` | Skip the confirmation |
| `--update` | Update already initialized projects |

Optional config in `~/.config/init-project/config.json`:

```json
{"lang": "en", "assumeYes": false, "autoUpdate": false}
```

`autoUpdate` updates every initialized project each time the skill loads. It is off by default because it edits other repositories, though it never commits and it postpones repositories on a working branch.

Tools the stack does not reveal can be declared per project in `.agents/config.json`:

```json
{"tools": ["ffmpeg"]}
```

## Delegation roles

T3 supplies the main thread’s identity. `init-project` proposes available models and saves only approved choices. Replace the example ids with your catalog ids in `.agents/config.json`.

```json
{
  "delegates": {
    "implement": [
      {"provider":"codex","model":"gpt-x"},
      {"provider":"claudeAgent","model":"opus-x"},
      {"provider":"antigravity","model":"gemini-x"}
    ],
    "review": [
      {"provider":"antigravity","model":"gemini-x"},
      {"provider":"codex","model":"gpt-x"},
      {"provider":"claudeAgent","model":"opus-x"},
      {"provider":"claudeAgent","model":"sonnet-x"},
      {"provider":"antigravity","model":"sonnet-x"}
    ],
    "fallback": [{"provider":"antigravity","model":"gemini-x"},{"provider":"claudeAgent","model":"opus-x"}]
  },
  "policy": {
    "excludeOrchestrator": true,
    "excludeImplementerFromReview": true,
    "preferDifferentProvider": true
  }
}
```

Every role accepts one target or an ordered list. Missing `mechanical` (simple changes) and `review` roles inherit `implement`. Optional `fallback` requires an authorized switch after two failures or an outage. Legacy `codexModel` still works. Append candidates with `bash skills/init-project/scripts/set-delegate.sh <path> implement --add <provider> <model>`.

The example reserves `sonnet-x` for reviews. If Gemini is unavailable, GPT orchestrates and Opus implements, Sonnet can review through Claude Agent. If Sonnet wrote code in any round, the resolver excludes both routes.

By default the resolver excludes the main model and, for reviews, every model that implemented the task, even on another provider. It prefers a different provider and keeps list order within each group. No eligible candidate returns `null` and exit 1. The main thread asks if it cannot implement. Unattended runs stop and report.

Each verified commit ends with a `Delegate: <provider>/<model> r<N>` trailer: the model whose round passed and how many rounds the task took. `git log --format='%(trailers:key=Delegate,valueonly)' | grep . | sort | uniq -c` shows how each model does on your code, which is a better guide for filling the roles than any benchmark.

Ask the main thread to "race this task" to send the same brief to two models in separate worktrees and keep the one that passes verification. It costs two runs, so it happens only when you ask.

## Night factory (draft)

With the `orchestrated` profile, the `night-factory` skill turns a label into an overnight queue. Ask the main thread to "set up a night factory for this project".

Every night at the time you choose it takes the issues labelled `night`, has the selected implementer implement each one in its own worktree, runs your verification commands itself, opens a pull request and works through the automatic review, fixing real findings for up to five rounds. A pull request that comes out clean (verification passed, review without findings, checks green, and either the whole issue or a self-contained part of it delivered) is merged; anything else stays a draft for you. After each merge it runs the verification again on the default branch, and stops merging if that fails. In the morning there is a report: what was merged, what waits for you, what was blocked and why. If the provider is down and the project records a `fallback` role, the night goes on with that model; without one, the run stops and the queue waits.

A second task, the triage, runs at another time of day (09:00 by default). It reads the open issues you wrote: the ones that are fully defined, or bugs it could trace, go into the queue without waiting for you; the rest get the `night-question` label and a comment with the questions, which the report repeats so you can answer in one pass. Each queued issue gets a short comment saying what will be built, and a quick pass one hour before the nightly run picks up the answers you gave during the day.

It never pushes to the default branch directly and never bypasses branch protection. Set it up with `--no-merge` to keep every pull request a draft, or `--no-triage` to label the queue yourself; `merge.enabled` and `triage.enabled` do the same from the config. To stop for a while, ask the main thread to pause the night factory: the scheduled tasks are disabled, not deleted. Settings live in `.agents/night-factory.json`:

```json
{"labels": {"queue": "night", "pr": "night-pr", "blocked": "night-blocked", "question": "night-question"},
 "maxIssues": 2, "implementationRounds": 3,
 "merge": {"enabled": true, "method": "squash"}, "triage": {"enabled": true, "maxIssues": 20},
 "review": {"rounds": 5, "reviewer": "chatgpt-codex-connector[bot]", "request": "@codex review", "waitMinutes": 30},
 "cutoff": "07:00", "verify": ["npm test"], "rules": ["No writes to real hardware."]}
```

Scheduled tasks open a thread even when there is nothing to do. With T3 Code's workflows turned on, ask the main thread to "launch the night factory through a workflow": a script checks the queue, the answers and the new or changed issues first, and a thread opens only when there is work. It starts in shadow mode, which records each decision without opening anything, so you can compare before switching.

The factory reads this file from the default branch on GitHub, so commit and merge it before the first night. The machine must be on, with T3 Code open, at the scheduled times. The protocol is new; expect it to change.

## Issues that are ready to build

In any initialized project, tell the main thread what you found: "create an issue for the bug where the export drops the last row, see `export.ts`", or "file a feature request for dark mode in the settings page". The `refine-issue` skill reads the code, traces the bug or pins down the feature, checks that no issue covers it already, writes acceptance criteria that can be checked and files the issue. It does not touch your working tree and it does not start fixing.

It stops to ask only when it cannot tell which issue you mean. Every other doubt is written into the issue under "Open questions", each with a proposed answer, so you can keep working. With a night factory, the triage picks the issue up from there: it queues the ones that are ready and asks you about the rest.

## Council review

In T3 Code with more than one provider enabled, ask the main thread to "have the council review this spec" (or a paper, a document, a UI from its code and screenshots). The `council` skill gives the same material to independent models from different providers, each of which audits it alone. The thread you asked is the mediator: it checks every finding against the material, merges them into one proposal and takes it back to the members until they ratify it, for at most three rounds.

You get a list: the changes everyone agreed on, the points that stayed in dispute with each position, and the findings that were rejected and why. Findings circulate without an author, and an objection without evidence from the material changes nothing, so the members agree on evidence and not on who said it. The council leaves what it reviews untouched; applying the list is a separate request.

By default it seats one member per provider (Claude Opus, GPT Astra on Codex, Gemini Neon), tells you which ones before it starts, and offers to record them at the end. Per project, in `.agents/council.json`:

```json
{"members": [
  {"provider": "claudeAgent", "model": "<model id>"},
  {"provider": "codex", "model": "<model id>", "effort": "xhigh"},
  {"provider": "antigravity", "model": "<model id>"}
]}
```

A full council is up to nine delegated runs, and the material is sent to each member's provider; if it holds secrets or personal data, the council asks before sending anything. The mediator cancels overdue members when T3 returns control. Ask for "one round" when you only want the independent audits and the mediator's merge.

## Undo

1. Remove the generated protocol and resolver, the Claude import and any generated config you no longer use. Delete the block between the `BEGIN` and `END` markers in `AGENTS.md`.
2. Remove the unwanted entries from `.claude/settings.json`, or restore it with git.
3. With the `orchestrated` profile, delete the project's section from `~/.codex/config.toml`, and `t3.json` if it was created.
4. Delete the project's line from `~/.config/init-project/ready`.
5. Delete `.agents/config.json` and `.agents/council.json` if you recorded delegation roles or council members. A project migrated from 1.x also keeps the originals in `.claude/`.
6. With a night factory, ask the main thread to remove it first: that deletes the scheduled tasks, the T3 workflow if you set one up, and `.agents/night-factory.json`. The four labels stay on GitHub; delete them there if you do not want them.

To remove the plugin itself: `claude plugin uninstall project-bootstrap@project-bootstrap`. For plain skills, delete their folders from the `--target` directories listed under Install.

## Learn more

[SECURITY.md](SECURITY.md) explains what it writes and its limits. [CONTRIBUTING.md](CONTRIBUTING.md) shows how to add a stack or integration; most take one small file.

## License

[MIT](LICENSE)
