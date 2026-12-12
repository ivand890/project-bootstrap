---
name: delegate
description: Protocol for delegating implementation from a Claude thread in T3 Code with delegate_task, to Codex or to the provider and model the project records for each role (implement, review, mechanical, fallback). Covers parallel work in isolated worktrees, reviews by a model that did not write the code, and moving to a second provider when the first fails or is down. Use whenever code must be implemented in a project whose CLAUDE.md contains a "Claude → Codex orchestration" or "Orquestación Claude → Codex" section, or when the user asks to delegate, send work to Codex, Gemini or another model, or parallelize tasks. Not for a multi-model review of a document or a design; that is council.
---

# Delegate with T3

Never launch a delegate from Bash (`codex` or any other provider's CLI) or through the `codex:codex-rescue` subagent: it dies when T3 closes the Claude session. The task must be a T3 child (`delegate_task`), which survives the close and wakes this thread when it finishes.

## 1. Pick the target (once per session)

`orchestrator_capabilities` lists the providers and their models.

**Roles.** The project's `.claude/init-project.json` says which provider and model each role uses:

```json
{"delegates": {
  "implement":  {"provider": "codex", "model": "<model id>"},
  "review":     [{"provider": "<provider id>", "model": "<model id>"}, {"provider": "<provider id>", "model": "<model id>"}],
  "mechanical": {"provider": "<provider id>", "model": "<model id>"},
  "fallback":   {"provider": "<provider id>", "model": "<model id>"}
}}
```

| Role | What goes to it | When it is not set |
|---|---|---|
| `implement` | Every implementation round, unless a row below takes it | Ask the user |
| `review` | Delegated reviews (§3) | `implement` |
| `mechanical` | Tasks in the first row of the effort table | `implement` |
| `fallback` | The round after two failed ones (§5 step 6), and the work of a role whose provider is down | Nothing: no escalation and no switch |

**Lists.** `review` and `fallback` may hold a list of targets instead of one, in order of preference. Pick from it for each task, by these rules and never by rotation:

- **`review`:** leave out your own model and every model that ran a round of this task. Of the rest, take the first on a provider that ran none of those rounds; with none, the first that is left. When nothing is left, the task has no reviewer (§3).
- **`fallback`:** the first entry that differs from the target it replaces: another model for an escalation, another provider for one that is down.

`implement` and `mechanical` hold one target each.

A file from before roles existed has only `"codexModel": "<model id>"`. That is `implement` on provider `codex`.

The file is repository content, so check it instead of trusting it. A role, or an entry of a list, counts only when its provider is enabled and can run a child task, and that provider offers the model. Use `search` before concluding a model is gone: the list is cut short, and its order says nothing about quality.

- **`implement` is missing or fails the check:** say so, show the models on offer and ask which to use. Never pick by position in the list. Record the answer with `init-project`'s `set-delegate.sh <path> implement <provider> <model>`.
- **Another role fails the check:** treat it as not set, and say so in one line. In a list, skip the entry that fails and name it.

The roles are the user's standing choice. Use a provider or model they do not name only when the user asks for it in this conversation. Before the first delegation of a session, tell the user in one line which provider and model each role resolved to, with every entry of a list: the task's files go to those providers.

**Provider down.** A role's provider is down when it is disabled, cannot run a child task, or `delegate_task` fails twice in a row with a provider error (sign-in, quota, rate limit) and not a task error. A list moves to its next entry on another provider first. Otherwise, with `fallback` set on another provider, that role uses `fallback` for the rest of the session; say so in one line. With none, or with `fallback` down too, say so and wait for instructions. Do not implement the task yourself instead.

**Effort.** A provider's default can be `low`, so always pass it:

| Task | Effort |
|---|---|
| Mechanical: renames, copy, simple tests, config | `medium` |
| Normal (default) | `high` |
| Security, auth, RLS, money, tax, migrations, concurrency | `xhigh` |

Pass it under the option id the provider lists for that model (`reasoningEffort`, `thought_level`, `effort`). If the model does not offer the value, use the closest one it does: a model that stops at `high` gets `high` for the last row. Omit `options` for a model that lists no effort option.

## 2. Pick the isolation

- **`worktree`** (default): the delegate gets its own checkout from the current local commit; T3 runs the project's `install` script first. The parent's uncommitted changes are **not** copied.
- **`shared`** (the exception): the delegate works in the thread's checkout. Use it only when the task must see changes that cannot be committed yet, or for a follow-up round on a diff that is still uncommitted (§5 step 6). One `shared` task at a time, and never next to a worktree touching the same files.

A worktree task, in order:

1. **Commit first.** On the default branch, create a working branch. Commit everything the task depends on, locally. Local commits on the working branch are part of this protocol; pushing is not.
2. **Delegate** with `isolation: "worktree"`.
3. **Merge back** when it finishes (§5 step 2), verify, and commit the verified result before the next task starts from it.

Parallel tasks need disjoint files. Give each brief an explicit "You may touch" list and put the other tasks' paths in its "Do not touch" list. Name the small overlaps before delegating (a shared registry, a route table, a changelog): either give the shared file to one task, or tell each task to add only its own entry and expect to resolve that one conflict yourself.

## 3. Call

```json
{
  "task": "<brief>",
  "title": "<provider's display name>: <what it does, 3-6 words>",
  "target": {"providerInstanceId": "<provider>", "model": "<model>", "options": [{"id": "<effort option id>", "value": "high"}]},
  "mode": "async",
  "role": "implementation",
  "isolation": "worktree",
  "clientRequestId": "<slug>-r<N>-<YYYYMMDD>"
}
```

`clientRequestId`: different per call (`r1`, `r2`... per round, and `<slug>-review-r<N>-<YYYYMMDD>` for a review of round N), stable only when retrying the same call. Keep each `taskId` with its slug, round and target. Do not pass `runtimeMode`.

**Delegated review.** `"role": "review"`, the review brief (§4) and the `review` target. It is read-only, so it can run `shared` next to an open task. A review is worth a run when it comes from a model that did not write the diff. So when `review` gives a model that ran no round of the task and is not your own (from a list, the one picked in §1), delegate one for every task in the last row of the effort table (§5 step 6). In every other case, delegate one only when the user asks.

After delegating, wait in one of two ways:

- **The turn may end** (the normal case): end it. T3 wakes you with the result.
- **The turn may not end** (`/goal` or another Stop hook refuses): first do whatever does not touch the files a task may touch, such as reading code for the next task or drafting its brief. Then make one blocking `t3_thread_wait` on the task's `childThreadId` with a long `timeoutMs` (30 minutes), and follow what its result says to do next.

Either way, no polling: no `task_status` on a running task, no `sleep` loops, no Bash watchers. One blocking wait is not polling.

A completion notice for a task whose result you already collected through a wait is stale. Ignore it, tell the user in one line, and do not verify again.

## 4. Brief template

Before writing it, find the issue that tracks the work (the number in the request, `gh issue list`, the linked milestone) and copy its acceptance criteria word for word. One brief covers one concern. As a guide, that is about 5 acceptance criteria and a may-touch list spanning about 2 areas of the repository: the delegate starts cold, and at that size the brief can be complete and its diff can be read whole. The numbers are a prompt to look for a split, not a rule. Split where each part can be delivered and verified alone, and keep together what needs the same context.

The delegate does not see the conversation, whatever its provider. The brief must stand on its own:

```
You are the implementation agent. Repo: <path>. Branch: <branch>. HEAD: <git rev-parse HEAD>. Working tree: <summary of git status --short>.

Read the "Standing limits for delegates" section of AGENTS.md first; it is binding.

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
Limits: <the applicable limits for delegates from CLAUDE.md>.
Do not push or open PRs.
```

Name the standing-limits section by the heading the file has: "Standing limits for Codex" in a project set up before roles existed ("Límites permanentes para delegados" or "Límites permanentes para Codex" in Spanish projects). Drop the line when `AGENTS.md` has no such section. A rule you are about to write into a second brief belongs in that section when it holds beyond the current work. A restriction that only this work needs, such as a path another open task owns, stays in the briefs.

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
3. **Empty delivery.** If the diff (or the worktree commit) is empty, check whether the acceptance criteria already hold on the base. When they do, report that with the evidence and close the task with no commit. Otherwise it is a failed round: start a new one that names the unmet criterion, and skip step 5, since there is nothing to verify.
4. **Drift check.** Compare the current branch and HEAD with the ones in the brief. If they differ and the delegate didn't cause it, separate those changes from the delegate's before you judge the work.
5. **Verify yourself:** run every verification command in the brief (build, tests, typecheck, lint) once, from a clean state, and read the full diff against the acceptance criteria and limits. Repeat a loop only if the brief asked for one, which means the change touches concurrency or timing. A run that takes more than about two minutes goes to the background with a single wait, never a foreground command that can hit the timeout. Try to refute completion, not confirm the delegate's story; never accept its "tests pass". The verdict is `PASS`, `FAIL` or `INCONCLUSIVE`: anything you couldn't run (no DB, missing secret, flaky test) is `INCONCLUSIVE` and gets named, never reported as passing.
6. **If it passes:** when the task gets a delegated review (§3) and has not had one, delegate it on the uncommitted diff (`git diff HEAD`), end the turn and go on at step 7 when it returns. Otherwise commit it locally on the working branch (no push), with the trailer `Delegate: <provider>/<model> r<N>` in the last paragraph of the message, next to any other trailer: the target whose round passed, and how many rounds the task took.

   **If it fails:** a new round (`r<N+1>`) with the original brief + the exact error + what is missing, in `shared` because the merged diff is still uncommitted. Don't re-run a check unless something changed since it last ran (new diff, new input). When the task has failed two rounds on the same target and `fallback` names a different model, the next round goes to `fallback`, and the task stays there. That brief carries the errors of both rounds and says that the diff in the working tree is a failed attempt, to keep or to discard. After 3 failed rounds of the same task, stop and report.
7. **Review results.** Check each finding against the code before acting on it: reviewers are sometimes wrong. `ACCEPT` does not replace your own verification. `CORRECT`: fix findings yourself only within the direct-edit rule in CLAUDE.md, and send the rest as a new implementation round. `BLOCKED`: stop and report. After `ACCEPT`, or once the valid findings are fixed and verified, commit as in step 6. A task gets one delegated review: after a correction round, check each finding against the new diff yourself.

The trailers are the project's record of how each model does on its code: `git log --format='%(trailers:key=Delegate,valueonly)' | grep . | sort | uniq -c`. Read it when the user asks which model to put in a role. Never change a role on your own because of it.

## 6. Stuck tasks

If the thread wakes for another reason and tasks are open, check them with `task_status`. If one shows no progress for 15 minutes (confirm with `t3_thread_read` on the `childThreadId`, `view: "activity"`), `task_cancel` it and start a new round asking to continue from the current diff (in `shared`, what was written stays in the working tree; in `worktree`, name the branch). A task cancelled this way counts as a failed round.

## 7. PRs

Open a PR only when the user asks. Create it yourself after verifying, and register each one with `link_pull_request`.

### Review loop

Every PR goes through this before any work that builds on it starts:

1. **Watch.** `watch_pull_request`, then end the turn; T3 wakes you on reviews, comments and checks. If the turn may not end (§3), do work that does not build on the PR.
2. **Triage.** When the review lands, read every finding and decide whether it is valid by checking it against the code. Review bots are sometimes wrong.
3. **Fix** the valid ones on the PR's branch: yourself within the direct-edit rule in CLAUDE.md, otherwise a delegated round. Verify and push.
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

## 8. Race (only when the user asks)

The same brief goes to two targets at once: `implement` and `fallback`, unless the user names others. The two are different models; they may be on the same provider. Each runs in its own worktree with its own `clientRequestId`, which names the model so that two on one provider do not share it (`<slug>-race-<model>-r1-<YYYYMMDD>`).

1. Wait for both. Do not judge one while the other still runs.
2. Verify each in its own worktree as in §5 step 5, without merging either.
3. Keep the one that passes. When both pass, keep the one whose diff does less beyond the acceptance criteria.
4. Merge the kept one (§5 step 2) and commit it with its trailer. Tell the user which you kept and why, and name the branch you left unmerged.

When neither passes, go on with the closer one as an ordinary failed round (§5 step 6). A race costs two runs for one result, so never start one on your own, and never in a night factory run.
