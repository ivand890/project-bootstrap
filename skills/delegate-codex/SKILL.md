---
name: delegate-codex
description: Protocol for delegating implementation to Codex from a Claude thread in T3 Code with delegate_task, including parallel work in isolated worktrees. Use whenever code must be implemented in a project whose CLAUDE.md contains a "Claude → Codex orchestration" or "Orquestación Claude → Codex" section, or when the user asks to delegate, send work to Codex or parallelize tasks.
---

# Delegate to Codex with T3

Never use the `codex:codex-rescue` subagent or launch Codex from Bash: it dies when T3 closes the Claude session. The task must be a T3 child (`delegate_task`), which survives the close and wakes this thread when it finishes.

## 1. Pick the target (once per session)

`orchestrator_capabilities` → provider `providerInstanceId: "codex"`.

Model: the `codexModel` recorded in the project's `.claude/init-project.json`. Never pick by position in the list: the order says nothing about quality, and the list is cut short. If the model is not listed, look it up with `search` before concluding it is gone. If nothing is recorded or the provider no longer offers it, say so, show the models on offer and ask which to use; do not switch on your own. Record the answer with `init-project`'s `set-codex-model.sh <path> <model>`.

The default `reasoningEffort` differs from model to model and can be `low`, so always pass it:

| Task | `reasoningEffort` |
|---|---|
| Mechanical: renames, copy, simple tests, config | `medium` |
| Normal (default) | `high` |
| Security, auth, RLS, money, tax, migrations, concurrency | `xhigh` |

## 2. Pick the isolation

- **`worktree`** (default): Codex gets its own checkout from the current local commit; T3 runs the project's `install` script first. Up to 3 tasks at a time. The parent's uncommitted changes are **not** copied.
- **`shared`** (the exception): Codex works in the thread's checkout. Use it only when the task must see changes that cannot be committed yet, or for a follow-up round on a diff that is still uncommitted (§5 step 6). One `shared` task at a time, and never next to a worktree touching the same files.

A worktree task, in order:

1. **Commit first.** On the default branch, create a working branch. Commit everything the task depends on, locally. Local commits on the working branch are part of this protocol; pushing is not.
2. **Delegate** with `isolation: "worktree"`.
3. **Merge back** when it finishes (§5 step 2), verify, and commit the verified result before the next task starts from it.

Parallel tasks need disjoint files. Give each brief an explicit "You may touch" list and put the other tasks' paths in its "Do not touch" list. Name the small overlaps before delegating (a shared registry, a route table, a changelog): either give the shared file to one task, or tell each task to add only its own entry and expect to resolve that one conflict yourself.

## 3. Call

```json
{
  "task": "<brief>",
  "title": "Codex: <what it does, 3-6 words>",
  "target": {"providerInstanceId": "codex", "model": "<model>", "options": [{"id": "reasoningEffort", "value": "high"}]},
  "mode": "async",
  "role": "implementation",
  "isolation": "worktree",
  "clientRequestId": "<slug>-r<N>-<YYYYMMDD>"
}
```

`clientRequestId`: different per round (`r1`, `r2`...), stable when retrying the same call. Keep each `taskId` with its slug and round. Do not pass `runtimeMode`.

A delegated review uses `"role": "review"` and the review brief (§4). It is read-only, so it can run `shared` next to an open task.

After delegating, wait in one of two ways:

- **The turn may end** (the normal case): end it. T3 wakes you with the result.
- **The turn may not end** (`/goal` or another Stop hook refuses): first do whatever does not touch the files a task may touch, such as reading code for the next task or drafting its brief. Then make one blocking `t3_thread_wait` on the task's `childThreadId` with a long `timeoutMs` (30 minutes), and follow what its result says to do next.

Either way, no polling: no `task_status` on a running task, no `sleep` loops, no Bash watchers. One blocking wait is not polling.

A completion notice for a task whose result you already collected through a wait is stale. Ignore it, tell the user in one line, and do not verify again.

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
Artifacts: put logs and other outputs in <a directory outside the repository, or a git-ignored path> and cite them by that path.
Limits: <the applicable "Limits for Codex" from CLAUDE.md>.
Do not push or open PRs.
```

Drop the "Standing limits" line when `AGENTS.md` has no such section ("Límites permanentes para Codex" in Spanish projects). A rule you are about to write into a second brief belongs in that section instead.

Ask for a repeat loop (the same tests N times) only when the change touches concurrency or timing.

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
5. **Verify yourself:** run every verification command in the brief (build, tests, typecheck, lint) once, from a clean state, and read the full diff against the acceptance criteria and limits. Repeat a loop only if the brief asked for one, which means the change touches concurrency or timing. A run that takes more than about two minutes goes to the background with a single wait, never a foreground command that can hit the timeout. Try to refute completion, not confirm Codex's story; never accept its "tests pass". The verdict is `PASS`, `FAIL` or `INCONCLUSIVE`: anything you couldn't run (no DB, missing secret, flaky test) is `INCONCLUSIVE` and gets named, never reported as passing.
6. If it passes, commit it locally on the working branch (no push). If it fails: a new round (`r<N+1>`) with the original brief + the exact error + what is missing, in `shared` because the merged diff is still uncommitted. Don't re-run a check unless something changed since it last ran (new diff, new input). After 3 failed rounds of the same task, stop and report.
7. **Review results:** `ACCEPT` does not replace your own verification. `CORRECT`: fix findings yourself only within the direct-edit threshold in CLAUDE.md, and send the rest as a new implementation round. `BLOCKED`: stop and report.

## 6. Stuck tasks

If the thread wakes for another reason and tasks are open, check them with `task_status`. If one shows no progress for 15 minutes (confirm with `t3_thread_read` on the `childThreadId`, `view: "activity"`), `task_cancel` it and start a new round asking to continue from the current diff (in `shared`, what was written stays in the working tree; in `worktree`, name the branch).

## 7. PRs

Open a PR only when the user asks. Create it yourself after verifying, and register each one with `link_pull_request`.

### Review loop

Every PR goes through this before any work that builds on it starts:

1. **Watch.** `watch_pull_request`, then end the turn; T3 wakes you on reviews, comments and checks. If the turn may not end (§3), do work that does not build on the PR.
2. **Triage.** When the review lands, read every finding and decide whether it is valid by checking it against the code. Review bots are sometimes wrong.
3. **Fix** the valid ones on the PR's branch: yourself within the direct-edit threshold in CLAUDE.md, otherwise a delegated round. Verify and push.
4. **Reply** on each finding's thread: the commit that fixes it, or why it is not valid.

If no review has arrived when the next task is ready, check once (`gh pr view <n> --json reviews,comments`, and the inline comments). With nothing there 15 minutes after the PR opened, or in a repository with no reviewer configured, go on and tell the user the PR is unreviewed. The watch stays on: a late review is handled when it wakes you, before the task after that.

### PRs that build on each other

Default: **stack**, because Claude usually cannot merge.

1. One task per PR. Base each PR on the previous branch: `gh pr create --base <previous branch>`.
2. Merge in order, oldest first, with merge commits. A squash or rebase rewrites the commits the later PRs sit on.
3. **Retarget before delete.** Before a merged branch is deleted, point the next PR at the default branch: `gh pr edit <next> --base <default branch>`. Deleting first can close the dependent PR.
4. A finding is fixed on its own PR while that PR is the tip. Once later PRs sit on it, leave the early branch alone: fixes for earlier PRs go in one PR at the tip, with a reply on each finding that links the fix.

The review loop is what keeps a stack short. A finding handled before the next task starts never needs the tip PR.

**No stack** when the user merges as the work goes, or has given merge authority: start the next task from the updated default branch after the previous PR merges. Never merge without being asked.
