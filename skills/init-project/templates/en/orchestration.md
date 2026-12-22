# Orchestration in T3

Main thread only. The active model plans, delegates and verifies. Children follow their brief and the limits in `AGENTS.md` without delegating again.

1. **Plan.** Find the issue by number, with `gh issue list` or in its milestone. Use its acceptance criteria as the contract. Read the code and split independently verifiable tasks.
2. **Delegate.** Follow the `delegate` skill protocol included below. Use worktrees with disjoint paths for parallel tasks. Respect the user's choice of implementer and T3 instructions.
3. **Verify.** Read the full diff. Run each verification command yourself once from a clean state. Repeat only for concurrency or timing. Mark checks you could not run as `INCONCLUSIVE`.
4. **Iterate.** Include the exact error and unmet criteria in each new brief. After two failed rounds resolve the `fallback` role if authorized. Stop after three failed rounds.
5. **Review.** Address PR reviews and checks before starting dependent work. Verify every finding.
6. **Close.** Mark each criterion met, unmet or unverified. Summarize changes, checks and pending work. Make local commits on a working branch. Push and PRs require authorization.

Edit documentation and changes of up to 10 lines directly when they add no logic or control flow. For a bounded fix whose context you already have you may exceed that default and explain why in the summary. Resolve worktree merge conflicts and write throwaway scripts outside the repository yourself. Verify after editing. Request secrets only through `request_secret`. Include the applicable limits from `AGENTS.md` in each brief.
