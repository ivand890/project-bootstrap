# project-bootstrap

[Español](README.es.md)

Prepare any repository for AI-assisted work in one command. `project-bootstrap` is a [Claude Code](https://code.claude.com) plugin that detects your stack and sets up plugins, safe permissions, agent guardrails and project scripts. Everything it does is idempotent, and it shows you a plan before changing anything.

```
> /init-project

| Profile     | base                                             |
| Plugins     | stripe, playwright                               |
| Permissions | deny reading .env files; ask before real Stripe calls |
| CLAUDE.md   | guardrails block added, your content kept        |
| Scripts     | install, dev, test, typecheck, lint, build       |
```

## Install

Requires Claude Code, `bash`, `git` and [`jq`](https://jqlang.org). Works on macOS, Linux and WSL.

```bash
claude plugin marketplace add ivand890/project-bootstrap
claude plugin install project-bootstrap@project-bootstrap
```

Then run `/project-bootstrap:init-project` inside a project, or ask Claude to "set up this project for agents".

To get a new version, run `claude plugin marketplace update project-bootstrap` and `claude plugin update project-bootstrap@project-bootstrap`, then `/project-bootstrap:init-project --update` to refresh the projects you already set up.

Prefer plain skills? `git clone` this repo and run `./install.sh` (add `--link` to follow `git pull`). This route does not include the SessionStart check.

## What it does

| Step | Result |
|---|---|
| **Detects the stack** | Reads manifests at the root and in monorepo folders, for every ecosystem below. A nested project gets its own commands unless the root declares it as a workspace member |
| **Installs plugins** | Project scope. Common services are automatic; language servers and the rest are suggested |
| **Writes permissions** | Merged into `.claude/settings.json`: denies `.env`, `.env.local`, `.env.*.local` and the usual stage files (`.env.development`, `.env.test`, `.env.staging`, `.env.production`, …), asks before deploys, migrations and billing actions |
| **Adds guardrails** | A managed block in `CLAUDE.md`, written through symlinks, your content untouched |
| **Generates scripts** | Install, dev, test, typecheck, lint and build commands, for you or for T3 Code |

### Profiles

- **`base`**: everything above. For any Claude Code user.
- **`orchestrated`**: adds the workflow where Claude plans and verifies while Codex implements, through [T3 Code](https://t3.codes). It also marks the project as trusted in Codex, registers it in T3 and uses the bundled `delegate` skill. With more providers enabled in T3, other models can take part of the work (see [Delegation roles](#delegation-roles)).

The profile is chosen automatically: `orchestrated` when T3 and Codex are on the machine, otherwise `base`. Force it with `--profile`.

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
| `--lang en\|es` | Language of the `CLAUDE.md` block. Default: the existing block, then config, then your locale |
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

Tools the stack does not reveal can be declared per project in `.claude/init-project.json`:

```json
{"tools": ["ffmpeg"]}
```

## Delegation roles

With the `orchestrated` profile, Codex implements by default. When T3 Code has more providers enabled (Gemini through Antigravity, for example), each role can go to a different model. `init-project` proposes a default and records it in `.claude/init-project.json` only when you say yes, with whatever you change: GPT Sol on Codex implements; GPT Sol, Gemini Neon and Claude Opus review, in that order; Gemini Argon is the fallback. Each is the newest version your providers offer, and a provider you have not enabled is left out.

```json
{"tools": ["ffmpeg"],
 "delegates": {
   "implement":  {"provider": "codex", "model": "<model id>"},
   "review":     [{"provider": "antigravity", "model": "<model id>"}, {"provider": "claudeAgent", "model": "<model id>"}],
   "mechanical": {"provider": "antigravity", "model": "<model id>"},
   "fallback":   {"provider": "antigravity", "model": "<model id>"}
 }}
```

| Role | What it gets | When it is not set |
|---|---|---|
| `implement` | Every implementation task | Claude asks you |
| `review` | A review of high-risk diffs (security, auth, money, migrations, concurrency) by a model that did not write them, before the commit | Reviews only when you ask |
| `mechanical` | Renames, copy, simple tests, config | `implement` |
| `fallback` | The third round of a task that failed twice, and all the work when the first provider is down | Claude stops and tells you |

`review` and `fallback` take one model or a list in order of preference. From a list, Claude picks for each task the first reviewer that wrote none of it, on another provider when there is one: if Neon implemented, Sol or Opus reviews. `implement` and `mechanical` take one model each.

Only `implement` is required, and a file that has only the older `"codexModel": "<model id>"` keeps working. Claude tells you at the start of a session which model each role resolved to, and uses no provider the file does not name.

Each verified commit ends with a `Delegate: <provider>/<model> r<N>` trailer: the model whose round passed and how many rounds the task took. `git log --format='%(trailers:key=Delegate,valueonly)' | grep . | sort | uniq -c` shows how each model does on your code, which is a better guide for filling the roles than any benchmark.

Ask Claude to "race this task" to send the same brief to two models in separate worktrees and keep the one that passes verification. It costs two runs, so it happens only when you ask.

## Night factory (draft)

With the `orchestrated` profile, the `night-factory` skill turns a label into an overnight queue. Ask Claude to "set up a night factory for this project".

Every night at the time you choose it takes the issues labelled `night`, has Codex (or the model in the `implement` role) implement each one in its own worktree, runs your verification commands itself, opens a pull request and works through the automatic review, fixing real findings for up to five rounds. A pull request that comes out clean (verification passed, review without findings, checks green, and either the whole issue or a self-contained part of it delivered) is merged; anything else stays a draft for you. After each merge it runs the verification again on the default branch, and stops merging if that fails. In the morning there is a report: what was merged, what waits for you, what was blocked and why. If the provider is down and the project records a `fallback` role, the night goes on with that model; without one, the run stops and the queue waits.

A second task, the triage, runs at another time of day (09:00 by default). It reads the open issues you wrote: the ones that are fully defined, or bugs it could trace, go into the queue without waiting for you; the rest get the `night-question` label and a comment with the questions, which the report repeats so you can answer in one pass. Each queued issue gets a short comment saying what will be built, and a quick pass one hour before the nightly run picks up the answers you gave during the day.

It never pushes to the default branch directly and never bypasses branch protection. Set it up with `--no-merge` to keep every pull request a draft, or `--no-triage` to label the queue yourself; `merge.enabled` and `triage.enabled` do the same from the config. To stop for a while, ask Claude to pause the night factory: the scheduled tasks are disabled, not deleted. Settings live in `.claude/night-factory.json`:

```json
{"labels": {"queue": "night", "pr": "night-pr", "blocked": "night-blocked", "question": "night-question"},
 "maxIssues": 2, "implementationRounds": 3,
 "merge": {"enabled": true, "method": "squash"}, "triage": {"enabled": true, "maxIssues": 20},
 "review": {"rounds": 5, "reviewer": "chatgpt-codex-connector[bot]", "request": "@codex review", "waitMinutes": 30},
 "cutoff": "07:00", "verify": ["npm test"], "rules": ["No writes to real hardware."]}
```

The scheduled tasks read this file from the default branch on GitHub, so commit and merge it before the first night. The machine must be on, with T3 Code open, at the scheduled times. The protocol is new; expect it to change.

## Issues that are ready to build

In any initialized project, tell Claude what you found: "create an issue for the bug where the export drops the last row, see `export.ts`", or "file a feature request for dark mode in the settings page". The `refine-issue` skill reads the code, traces the bug or pins down the feature, checks that no issue covers it already, writes acceptance criteria that can be checked and files the issue. It does not touch your working tree and it does not start fixing.

It stops to ask only when it cannot tell which issue you mean. Every other doubt is written into the issue under "Open questions", each with a proposed answer, so you can keep working. With a night factory, the triage picks the issue up from there: it queues the ones that are ready and asks you about the rest.

## Council review

In T3 Code with more than one provider enabled, ask Claude to "have the council review this spec" (or a paper, a document, a UI from its code and screenshots). The `council` skill gives the same material to independent models from different providers, each of which audits it alone. The thread you asked is the mediator: it checks every finding against the material, merges them into one proposal and takes it back to the members until they ratify it, for at most three rounds.

You get a list: the changes everyone agreed on, the points that stayed in dispute with each position, and the findings that were rejected and why. Findings circulate without an author, and an objection without evidence from the material changes nothing, so the members agree on evidence and not on who said it. The council leaves what it reviews untouched; applying the list is a separate request.

By default it seats one member per provider (Claude Opus, GPT Astra on Codex, Gemini Neon), tells you which ones before it starts, and offers to record them at the end. Per project, in `.claude/council.json`:

```json
{"members": [
  {"provider": "claudeAgent", "model": "<model id>"},
  {"provider": "codex", "model": "<model id>", "effort": "xhigh"},
  {"provider": "antigravity", "model": "<model id>"}
]}
```

A full council is up to nine delegated runs, and the material is sent to each member's provider; if it holds secrets or personal data, the council asks before sending anything. A member that hangs is cancelled at a deadline, so a council always ends with a report. Ask for "one round" when you only want the independent audits and the mediator's merge.

## Undo

1. Delete the block between the `BEGIN` and `END` markers in `CLAUDE.md`.
2. Remove the unwanted entries from `.claude/settings.json`, or restore it with git.
3. With the `orchestrated` profile, delete the project's section from `~/.codex/config.toml`, and `t3.json` if it was created.
4. Delete the project's line from `~/.config/init-project/ready`.
5. Delete `.claude/init-project.json` and `.claude/council.json` if you recorded delegation roles or council members.
6. With a night factory, ask Claude to remove it first: that deletes the scheduled tasks and `.claude/night-factory.json`. The four labels stay on GitHub; delete them there if you do not want them.

To remove the plugin itself: `claude plugin uninstall project-bootstrap@project-bootstrap`.

## Learn more

[SECURITY.md](SECURITY.md) explains what it writes and its limits. [CONTRIBUTING.md](CONTRIBUTING.md) shows how to add a stack or integration; most take one small file.

## License

[MIT](LICENSE)
