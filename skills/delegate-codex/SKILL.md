---
name: delegate-codex
description: Protocol for delegating implementation to Codex from a Claude thread in T3 Code with delegate_task, including parallel work in isolated worktrees. Use whenever code must be implemented in a project whose CLAUDE.md contains a "Claude → Codex orchestration" or "Orquestación Claude → Codex" section, or when the user asks to delegate, send work to Codex or parallelize tasks.
---

# Delegate to Codex with T3

Never use the `codex:codex-rescue` subagent or launch Codex from Bash: it dies when T3 closes the Claude session. The task must be a T3 child (`delegate_task`), which survives the close and wakes this thread when it finishes.

## 1. Pick the target (once per session)

`orchestrator_capabilities` → provider `providerInstanceId: "codex"`. Model: the first in its list (the most recent). T3 defaults to `reasoningEffort: low`, so always pass it:

| Task | `reasoningEffort` |
|---|---|
| Mechanical: renames, copy, simple tests, config | `medium` |
| Normal (default) | `high` |
| Security, auth, RLS, money, tax, migrations, concurrency | `xhigh` |

## 2. Pick the isolation

- **`shared`** (default): Codex works in the thread's checkout and sees uncommitted changes. One `shared` task at a time.
- **`worktree`**: its own checkout from the current local commit; T3 runs the project's `install` script first. Use it to **parallelize** independent tasks (disjoint files), up to 3 at a time. The parent's uncommitted changes are **not** copied: if the task depends on them, use `shared`.

Do not mix a `shared` task with worktrees touching the same files.

## 3. Call

```json
{
  "task": "<brief>",
  "title": "Codex: <what it does, 3-6 words>",
  "target": {"providerInstanceId": "codex", "model": "<model>", "options": [{"id": "reasoningEffort", "value": "high"}]},
  "mode": "async",
  "role": "implementation",
  "isolation": "shared",
  "clientRequestId": "<slug>-r<N>-<YYYYMMDD>"
}
```

`clientRequestId`: different per round (`r1`, `r2`...), stable when retrying the same call. Keep each `taskId` with its slug and round. Do not pass `runtimeMode`.

A delegated review uses `"role": "review"` and the review brief (§4). It is read-only, so it can run `shared` next to an open task.

After delegating, **end the turn**. No polling or Bash watchers: T3 wakes you with the result.

## 4. Brief template

Before writing it, find the issue that tracks the work (the number in the request, `gh issue list`, the linked milestone) and copy its acceptance criteria word for word. One brief covers one concern, at most 5 acceptance criteria and a may-touch list spanning at most 2 areas of the repository. Over any of those limits, split it into more tasks.

Codex does not see the conversation. The brief must stand on its own:

```
You are the implementation agent. Repo: <path>. Branch: <branch>. HEAD: <git rev-parse HEAD>. Working tree: <summary of git status --short>.

Read the "Standing limits for Codex" section of AGENTS.md first; it is binding.

Issue: <#N and URL, or "none">.
Goal: <what and why, 1-3 sentences>.
Context: <relevant files, functions, business rules>.
You may touch: <paths>. Do not touch: <paths>.
Acceptance criteria (the issue's, verbatim):
- <checkable 1>
- <checkable 2>
Deviations from the issue: <each criterion left out or changed, and why; or "none">.
Verification (run it and report the output): <the project's test/typecheck/lint commands>.
Limits: <the applicable "Limits for Codex" from CLAUDE.md>.
Do not push or open PRs.
```

Drop the "Standing limits" line when `AGENTS.md` has no such section ("Límites permanentes para Codex" in Spanish projects). A rule you are about to write into a second brief belongs in that section instead.

Only with `isolation: "worktree"`, add:

```
When done, commit on this worktree's branch (no push) and end your reply with:
WORKTREE=<pwd>  BRANCH=<git rev-parse --abbrev-ref HEAD>  COMMIT=<git rev-parse HEAD>
```

Review brief (delegated reviews and re-checks):

```
You are a read-only reviewer. Repo: <path>. Branch: <branch>. HEAD: <sha>.
Review: <diff range or files> against this contract:
<goal + acceptance criteria from the implementation brief>
Focus: correctness, security, regressions, edge cases, missing tests. No style-only feedback.
Do not edit files.
Reply with a verdict first, ACCEPT, CORRECT or BLOCKED, then findings ordered by severity.
Each finding gives file:line, reproducible evidence, and the smallest correction that fixes it.
```

## 5. On waking

1. `task_status(taskId)` → `summary`. If `workState` is not `result_available`, keep waiting (end the turn). A review result skips steps 2–6 (it is read-only, so its diff is empty): go to step 7.
2. **Worktree:** bring the work to the main checkout without committing: `git merge --squash <BRANCH>` (or `git cherry-pick --no-commit <COMMIT>`). If parallel tasks conflict, resolve it yourself or start a `shared` round to resolve it.
3. **Empty delivery is a failure.** If the diff (or the worktree commit) is empty, start a new round. Don't verify.
4. **Drift check.** Compare the current branch and HEAD with the ones in the brief. If they differ and Codex didn't cause it, separate those changes from Codex's before you judge the work.
5. **Verify yourself:** run the verification commands and read the full diff against the acceptance criteria and limits. Try to refute completion, not confirm Codex's story; never accept its "tests pass". The verdict is `PASS`, `FAIL` or `INCONCLUSIVE`: anything you couldn't run (no DB, missing secret, flaky test) is `INCONCLUSIVE` and gets named, never reported as passing.
6. If it fails: a new round (`r<N+1>`) with the original brief + the exact error + what is missing. Don't re-run a check unless something changed since it last ran (new diff, new input). After 3 failed rounds of the same task, stop and report.
7. **Review results:** `ACCEPT` does not replace your own verification. `CORRECT`: fix small findings yourself and send larger ones as a new implementation round. `BLOCKED`: stop and report.

## 6. Stuck tasks

If the thread wakes for another reason and tasks are open, check them with `task_status`. If one shows no progress for 15 minutes (confirm with `t3_thread_read` on the `childThreadId`, `view: "activity"`), `task_cancel` it and start a new round asking to continue from the current diff (in `shared`, what was written stays in the working tree; in `worktree`, name the branch).

## 7. PRs

If the user asks for a PR: create it yourself after verifying, and register each PR with `link_pull_request`.
