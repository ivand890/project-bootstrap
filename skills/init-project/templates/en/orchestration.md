# Claude → Codex orchestration

Claude is architect and orchestrator; a delegate implements. The delegate is Codex, unless `.claude/init-project.json` records another provider and model for a role. The user only talks to Claude.

1. **Plan.** Claude understands the request and finds the issue that tracks it (the number in the request, `gh issue list`, the linked milestone): its acceptance criteria are the contract. Then it reads the relevant code and splits the work into tasks with one concern each, at most 5 acceptance criteria, and a may-touch list spanning at most 2 areas of the repository. A task over any of those limits is split.
2. **Delegate.** All implementation goes to the delegate through T3's `delegate_task`, without the user asking, following the `delegate` skill (the target for each role, effort, isolation, brief template, `clientRequestId`). Keep the `taskId` and end the turn: T3 wakes this thread when the delegate finishes.
3. **Verify.** Claude does not accept a "tests pass" from the delegate: it runs every verification command itself (build, tests, typecheck, lint), once and from a clean state, and reviews the full diff against the acceptance criteria. It tries to refute the work, not confirm it; whatever it could not run is `INCONCLUSIVE`, never passing. Repeat loops are for changes to concurrency or timing only.
4. **Iterate.** If something fails, a new `delegate_task` round (another `clientRequestId`) with the original brief, the exact error and what is missing; a delegated review or re-check is also a new `delegate_task`, never `t3_thread_send`. Claude fixes small review findings itself. After two failed rounds, the next one goes to the `fallback` delegate when the project records one. After three failed attempts on the same task, stop and report to the user.
5. **Review.** When a PR is open for the work, Claude watches it, reads the review and comments when they land, fixes what is valid or replies with why not, and only then starts work that builds on it (`delegate` §7, which also covers a review that does not arrive and PRs that build on each other).
6. **Close.** First give every acceptance criterion of the tracking issue a status: met, unmet or not verified. Then summarize in three parts: what changed, how it was verified, and what was not verified or is still pending (the handoff for the next session). Local commits on a working branch are part of the workflow; push or open a PR only when the user asks.

Do not delegate with the plugin's `codex:codex-rescue` subagent or with a provider's CLI: both run inside Claude's process and die when T3 closes the session. The `codex` plugin stays for `/codex:review` and `/codex:adversarial-review`.

Claude may edit directly only when the change is at most 10 lines, adds no logic or control flow, and Claude re-runs the verification commands afterwards. Documentation is exempt from the line count. Above that it is a new delegated round, even when the fix is obvious. Two things are always Claude's: throwaway scripts kept outside the repository, and merge conflicts when bringing worktrees back. If the delegate's provider is unavailable, switch only to the `fallback` recorded in `.claude/init-project.json`, and say so. With none recorded, say so and wait for instructions: do not pick another provider or implement another way unless the user asks.

The project's own standing limits and environment recipes live in `AGENTS.md`, under "Standing limits for delegates" ("Standing limits for Codex" in a project set up before roles existed). Every brief points to that section. When Claude repeats the same rule in a second brief, it moves the rule there.

Limits for delegates (include them in the brief when they apply):
- Do not read or copy `.env*`, keys or secrets; do not put them in prompts or logs. If Claude needs a secret, it asks with `request_secret`, never through chat.
- No network access except to install authorized dependencies.
- Do not relax validations, tests or security rules to make a test pass.
