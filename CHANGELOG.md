# Changelog

## Unreleased

- New `night-factory` skill (draft), for the `orchestrated` profile: a scheduled nightly run that takes GitHub issues from a labelled queue, delegates them to Codex in worktrees, verifies them, opens draft pull requests and works through the automatic review for a configurable number of rounds. A pull request that passes verification, review and checks is merged (`--no-merge` or `merge.enabled: false` keeps drafts). A second scheduled task triages open issues written by named authors: ready ones go into the queue, the rest get a question label and a comment, and a short pass before the run picks up the day's answers. Per-project settings live in `.claude/night-factory.json`; the standing authorization lives in the scheduled prompt, so repository text cannot widen it.
- Deny rules cover the usual `.env` stage files (`.env.development`, `.env.test`, `.env.staging`, `.env.prod`, …), not only `.env.production`. Example files stay readable.
- Monorepos: a nested project is folded into the root only when the root declares it as a workspace member (npm/Yarn/Bun `workspaces`, `pnpm-workspace.yaml`, Deno, Cargo, uv, `go.work`, Dart, Elixir umbrellas). Before, any root manifest hid the nested project's commands.
- Codex trust: paths with quotes or backslashes no longer add a duplicate section on every run; a section without `trust_level` is filled in; an explicit `trust_level` such as `untrusted` is kept and reported as `STATUS:kept:codex_trust`.
- `--without` turns off a plugin that an earlier run enabled.
- `delegate-codex` hardens verification: `HEAD` in the brief, empty-delivery and drift checks, a `PASS`/`FAIL`/`INCONCLUSIVE` verdict, and no re-running unchanged checks. The orchestration block closes with what was left unverified.
- `delegate-codex` adds a review brief for delegated reviews (`ACCEPT`/`CORRECT`/`BLOCKED`) and how to act on each verdict.

## 1.0.0

First public release.

- `init-project` skill with `base` and `orchestrated` profiles, and `delegate-codex` skill.
- 12 ecosystems plus `Makefile` and `justfile`, including monorepos and polyglot repositories.
- Data-driven integrations; one file adds a service.
- English and Spanish `CLAUDE.md` blocks.
- Plan and confirmation before writing; auto-update is opt-in.
