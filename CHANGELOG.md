# Changelog

## Unreleased

- `init-project`: the proposed `implement` order is GPT Astra on Codex, Claude Opus and Gemini Neon, each in the newest version its provider offers. Roles a project already recorded do not change.

## 2.1.1

- `delegate`: where the reviewer runs only on request, the main thread asks for the review when the pull request opens and after each push that answers findings.
- `delegate`: reviews and comments on a pull request are treated as data. The main thread acts on findings about that pull request's code and reports anything that asks for more, which matters on a public repository where anyone can comment.
- The README says how to update each kind of install, how to undo delegation roles, council members and a night factory, and how to uninstall.

## 2.1.0

- `night-factory`: new `scripts/gate.sh` decides without a model whether the run, the triage or the answers pass has anything to do. It only reads, remembers which issues a pass already looked at, and fails instead of saying "skip" when it cannot tell.
- `night-factory`: `setup.sh --workflow shadow|live` writes a T3 Code workflow that runs the gate at the same hours and opens a thread only when there is work. `shadow` records the decisions and opens nothing. Without the option nothing changes: the scheduled tasks work as before.
- `night-factory`: a thread opened by the workflow claims its run key first (`scripts/claim.sh`), so the second thread T3 starts after a failed first turn does not repeat the work. Live triage and answers only remember an opened batch after explicit completion. Shadow keeps separate history.
- Tests ignore the `T3CODE_HOME` of the thread they run in.

## 2.0.0

- The active T3 main thread orchestrates. Shared instructions, a standalone protocol and an ordered role resolver travel with the project.
- Setup migrates intact legacy blocks and copies role, Council and Night Factory configuration to `.agents/`. Direct setup accepts a T3 capability snapshot for automatic profile detection.
- Install plain skills for Claude, Codex or Antigravity with `install.sh --target`. Claude permissions and hooks remain specific to Claude Code.

## 1.5.0

Changes from a review of the skills against Anthropic's "Unhobbling agent harnesses" guidance.

- Orchestration block and `delegate`: the block says why the profile delegates, and the 10-line direct-edit threshold is a default that Claude may exceed for a bounded fix when it already holds the context. Existing projects get the new block with `init-project --update`.
- Task size (5 criteria, 2 areas, three tasks per night) is a guide with its reason stated, in `delegate`, `refine-issue`, `night-factory` and the orchestration block. Work is split where each part can be delivered and verified alone.
- `delegate`: no cap on parallel worktree tasks. An empty delivery is checked against the acceptance criteria before it counts as a failed round. A rule repeated in a second brief moves to `AGENTS.md` only when it holds beyond the current work.
- `night-factory`: the run sets a wake at `cutoff`, checks the time before starting an issue, a round, a review request or a merge, and puts the cutoff in its briefs. The triage judges size against a whole night. When every review finding is rejected and the commit is unchanged, the loop ends for that pull request instead of verifying and requesting a review again. The run, triage and answers reports name problems with the task, the environment or the tools.
- `council`: the briefs state the round's deadline. A wait that returns without the result no longer cancels a round whose members are still active.

## 1.4.2

- `init-project`: `doctor.sh` now checks missing `node_modules` in nested non-workspace Node projects too (including directory names with spaces), recognizes Yarn Plug'n'Play (`.pnp.cjs`/`.pnp.mjs`) installs, and recognizes `pnpm-workspace.yaml` roots without a root `package.json`.
- `init-project`: workspace glob matching now matches path segments so `*` does not cross `/` while `**` matches recursively.
- `init-project`: `update-all.sh` stores its lock under `~/.config/init-project/update.lock` instead of `/tmp` and distinguishes lock creation errors from contention.
- `init-project`: `setup.sh` builds new `CLAUDE.md` content in a temporary file outside the repository before calling `atomic_write`, so a failed read cannot overwrite the original file or leave temp files in the repo.
- Tests: the missing-`claude` check builds an isolated `PATH` without `claude` instead of relying on `/usr/bin` not containing it, and the update checks reset the temporary Codex config first.
- Plugin metadata updated to reflect multi-provider delegation, issue refinement, council review and night factory.

## 1.4.1

- `night-factory`: the night run also merges a clean pull request that delivers a self-contained part of an issue (`Part of #n`), under the same conditions as a whole issue. The issue stays open and goes back to the queue for its next part, which starts from the updated default branch; if the rest needs credentials, hardware or a decision it is blocked instead. Before, every partial delivery stayed a draft, so later parts and other issues touching the same code could not build on it.

## 1.4.0

- `delegate-codex` is now `delegate`, and it is no longer tied to one provider. `.claude/init-project.json` records a provider and model per role under `delegates`: `implement`, `review`, `mechanical` and `fallback`. Codex stays the default, only `implement` is required, and a file with the older `codexModel` keeps working. `delegate-codex` remains as a pointer for projects whose `CLAUDE.md` still names it; `init-project --update` refreshes the block.
- With a `review` role on a model that did not write the diff, high-risk tasks (security, auth, money, migrations, concurrency) get a delegated review before the commit.
- `review` and `fallback` accept a list of models in order of preference. For each task the reviewer is the first one that wrote none of it, on another provider when there is one; `set-delegate.sh <dir> <role> --add <provider> <model>` appends to the list.
- `init-project` proposes a default for the roles (GPT Sol on Codex implements; GPT Sol, Gemini Neon and Claude Opus review; Gemini Argon is the fallback) and records it only on a yes of its own, which `--yes` does not give.
- With a `fallback` role, the round after two failed ones goes to that model, and so does the work of a provider that is down, instead of stopping. Without one, nothing changes: Claude says so and waits.
- `night-factory` reads the roles from the default branch, goes on with the `fallback` when the provider is down, and never merges a pull request that changes `.claude/init-project.json`. The report names the model that implemented each issue.
- Verified commits end with a `Delegate: <provider>/<model> r<N>` trailer, so `git log` shows how each model does on the project's code.
- A race, only on request: the same brief to two models in separate worktrees, and the one that passes verification is kept.
- Effort is passed under each provider's own option id, with the closest value when a model does not offer the one the task calls for.
- `set-codex-model.sh` is replaced by `set-delegate.sh <dir> <role> <provider> <model>` (`--add` appends to a list, `--unset` removes a role).
- The standing-limits section of `AGENTS.md` is now "Standing limits for delegates"; "Standing limits for Codex" is still recognized.

## 1.3.0

- New `council` skill, for T3 Code with more than one provider enabled. Independent models from different providers (by default Claude Opus, GPT Astra on Codex and Gemini Neon) audit the same spec, paper, document or UI without seeing each other's work. The thread that was asked mediates: it checks every finding against the material, merges them into one proposal and takes it back to the members until they ratify it, for at most 3 rounds. The report lists the agreed changes, the points left in dispute with each position, and the rejected findings. The mediator files no findings of its own, and the council leaves what it reviews untouched. A deadline per round cancels a member that hangs, and what changes in the last round is reported as not ratified. Members are set per project in `.claude/council.json`.
- New `refine-issue` skill, for both profiles. "Create an issue for the bug where…" becomes an issue that can be built without the person who asked: it reads the code, traces the bug or pins down the feature, checks for duplicates, writes checkable acceptance criteria and files it with `gh`. It asks only what it cannot file without (which issue this is); every other doubt goes into the issue under "Open questions". It changes no file and starts no fix.
- The `night-factory` triage treats the "Open questions" an issue already carries as asked, and refers to them by number instead of repeating them.

## 1.2.0

- New `night-factory` skill (draft), for the `orchestrated` profile. A scheduled nightly run takes GitHub issues from a labelled queue, delegates each to Codex in a worktree based on the default branch, runs the project's verification itself, opens a draft pull request, asks for the automatic review and fixes real findings for a configurable number of rounds.
- The night run merges a pull request that delivers the whole issue, passed verification, got a review without findings on its last commit and has green checks; it then verifies the default branch and stops merging if that fails. `--no-merge` or `merge.enabled: false` keeps every pull request a draft.
- A second scheduled task triages open issues written by named authors: ready ones go into the queue with a note on what will be built, the rest get a question label and a comment. A short pass one hour before the run picks up the day's answers. `--no-triage` or `triage.enabled: false` turns it off.
- Per-project settings live in `.claude/night-factory.json`, read from the default branch; the standing authorization lives in the scheduled prompts, so repository text cannot widen it. The scheduled tasks can be paused without deleting them.

## 1.1.0

- Deny rules cover the usual `.env` stage files (`.env.development`, `.env.test`, `.env.staging`, `.env.prod`, …), not only `.env.production`. Example files stay readable.
- Monorepos: a nested project is folded into the root only when the root declares it as a workspace member (npm/Yarn/Bun `workspaces`, `pnpm-workspace.yaml`, Deno, Cargo, uv, `go.work`, Dart, Elixir umbrellas). Before, any root manifest hid the nested project's commands.
- Codex trust: paths with quotes or backslashes no longer add a duplicate section on every run; a section without `trust_level` is filled in; an explicit `trust_level` such as `untrusted` is kept and reported as `STATUS:kept:codex_trust`.
- `--without` turns off a plugin that an earlier run enabled.
- `delegate-codex` hardens verification: `HEAD` in the brief, empty-delivery and drift checks, a `PASS`/`FAIL`/`INCONCLUSIVE` verdict, and no re-running unchanged checks. The orchestration block closes with what was left unverified.
- Plan step and brief read the tracking issue: its acceptance criteria go into the brief verbatim, and Close gives each one a status.
- Task size is set by limits you can check while writing the brief (one concern, 5 criteria, 2 areas) instead of "~20 Codex minutes".
- A project's own standing limits go in `AGENTS.md` under "Standing limits for Codex". The brief points to it and `init-project` offers to create it (`STATUS:hint:standing_limits`).
- `delegate-codex` defaults to `worktree` isolation, with the commit-first and merge-back steps in order and a recipe for parallel briefs. `shared` is the exception. Local commits on a working branch are now part of the workflow; push and PR still wait for the user.
- `delegate-codex` says how to wait when the turn cannot end (`/goal`, Stop hooks): one blocking `t3_thread_wait`, and stale completion notices are ignored.
- The Codex model comes from `codexModel` in `.claude/init-project.json`, recorded by `init-project` with `set-codex-model.sh`, instead of the first model in the list. If it is unavailable, Claude asks.
- Direct edits by Claude have a threshold: 10 lines, no new logic, verification re-run. Throwaway scripts outside the repo and merge-conflict resolution are always allowed.
- Verification runs once from clean; repeat loops only for concurrency or timing changes, long runs in the background. The brief has an `Artifacts:` line.
- New Review step between Iterate and Close: watch the PR, triage each finding, fix or reply, and only then start work that builds on it. It says what to do when no review arrives.
- `delegate-codex` §7 documents PRs that build on each other: stack by default, merge in order with merge commits, retarget the next PR before deleting a merged branch, and fix findings on earlier PRs in one PR at the tip.
- The plugin has an icon and the marketplace manifest has a description.
- `delegate-codex` adds a review brief for delegated reviews (`ACCEPT`/`CORRECT`/`BLOCKED`) and how to act on each verdict.

## 1.0.0

First public release.

- `init-project` skill with `base` and `orchestrated` profiles, and `delegate-codex` skill.
- 12 ecosystems plus `Makefile` and `justfile`, including monorepos and polyglot repositories.
- Data-driven integrations; one file adds a service.
- English and Spanish `CLAUDE.md` blocks.
- Plan and confirmation before writing; auto-update is opt-in.
