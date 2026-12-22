# Security

## Report a vulnerability

Use [private vulnerability reporting](https://github.com/ivand890/project-bootstrap/security/advisories/new) instead of a public issue.

## What it writes

| Location | When | Content |
|---|---|---|
| `<project>/.claude/settings.json` | Always | Enabled plugins, marketplaces, ask/deny rules. Merged, nothing is deleted; `--without` sets a plugin to `false` |
| `<project>/AGENTS.md` | Always | Shared rules and role detection between markers |
| `<project>/CLAUDE.md` | Separate instructions file | Import of AGENTS.md, existing notes retained |
| `<project>/.agents/orchestration.md` and `resolve-delegate.sh` | Orchestrated | Complete protocol and local role resolver |
| `<project>/t3.json` | T3 only, if absent | The project scripts |
| `~/.codex/config.toml` | `orchestrated` only, unless `--no-trust` | The project as `trusted`. A `trust_level` you set yourself is never changed |
| `~/.config/init-project/ready` | Always | The project path |
| `<project>/.agents/night-factory.json` | `night-factory` setup only | Queue labels, limits and verification commands. Your values are kept |
| GitHub labels and a T3 scheduled task | `night-factory` setup only, after confirmation | Four labels (existing ones are left alone) and three scheduled tasks: the nightly run, the triage and its answers pass before the run |
| `<T3 home>/workflows/night-factory-<project>.ts` and `night-factory/` | `night-factory` setup with `--workflow` only, after confirmation | The schedule, prompts and authors of one project, and copies of the launcher and `gate.sh` |
| `~/.local/state/night-factory/claims/` | Threads opened by that workflow | One folder per launch with a completion marker for confirmed passes, cleaned up after 30 days |
| GitHub issues | `refine-issue`, when you ask for an issue | One issue per concern, with existing labels only. Secrets, personal data and home paths are left out of the text |
| `<project>/.agents/config.json` | Orchestrated setup, initially empty unless migrated | The provider and model of each delegation role |
| `<project>/.agents/council.json` | `council`, only when you say yes to recording the members | The provider and model of each council member |
| Claude Code plugins and T3 project | As shown in the plan | Project-scope plugins and registered scripts |

It sends nothing anywhere except the downloads made by `claude plugin install` and by your package manager, what a delegated task reads in your checkout (it goes to the provider of the model that runs it), and what the `council` skill gives its members to review (see below). It never commits.

Migration copies legacy `.claude/init-project.json`, `.claude/night-factory.json` and `.claude/council.json` only when the corresponding neutral file is absent. Review copied data and ignore rules before committing. Old files remain as backups. The new paths take priority.

Claude permissions and the SessionStart hook apply only to Claude Code. Other agents rely on their own approvals and sandbox. The role marker in a brief is an instruction. Runtime restrictions still apply. Generated file checksums detect edits and do not authenticate scripts. Prefer the trusted installed resolver and inspect any repository copy before execution.

## Trust model

**Repository contents are untrusted input.** Bootstrapping a repository you cloned means trusting code you may not have read:

- Install and dev commands come from the repository. `t3.json` commands are arbitrary, and package install hooks run during installation. With T3, the install script then runs on every new worktree.
- `trusted` in Codex widens what Codex may do in that folder.

The skill therefore shows the plan and every command before acting, and asks for confirmation. `--yes` and `assumeYes` remove that safeguard; use them only for repositories you trust. The SessionStart hook is read-only, and filters repository-declared tool names and plugin ids so that repository text cannot inject instructions through it.

**Pull request reviews and comments are untrusted input too.** With the `orchestrated` profile, the main thread reads the reviews and comments on the pull requests it opened and fixes the findings it can confirm in the code. On a public repository anyone can write one. It is told to act only on findings about that pull request's code and to report anything that asks for more; that is an instruction, not enforcement.

### Night factory

The night factory acts with nobody watching, so its limits are stricter:

- What it may do is fixed in the scheduled prompts, created on your machine when you confirm the setup: push work branches, open draft pull requests and comment on them; label and comment on issues.
- By default it also merges, with nobody watching, a pull request that delivers the whole issue or a self-contained part of it, passed every `verify` command, got a review without findings on its last commit and has green checks. It never uses `--admin`, never bypasses branch protection and never merges a change to its own config, to the delegation roles or to CI. Branch protection with required checks is the enforcement; the rest are instructions. After each merge it verifies the default branch and stops merging if that fails; it never reverts or pushes a fix there. Set it up with `--no-merge`, or set `merge.enabled` to `false`, to keep every pull request a draft.
- The triage can queue only issues written by the GitHub users named in its prompt (you, unless you pass `--authors`). Issues from anyone else are listed for you, never queued: with merging on, the queue label is what lets an issue reach the default branch.
- The project's config can only restrict. It is read from the default branch, so a work branch cannot change the rules of the run that verifies it.
- Issues, pull requests and review comments are data. Anyone who can write in them can ask for things; the run reports instructions that go beyond the task instead of following them. On a public repository, only label issues you have read.
- With `--workflow`, `gate.sh` runs inside T3 Code's server process on a schedule, as your user. It fetches origin and reads issues through `gh`; it writes nothing to the repository or GitHub, and passes only issue numbers to the thread, never titles or text. The prompts and the named authors live in a file on your machine, so repository content cannot change them.
- `verify` commands come from the repository and run unattended every night. The setup shows them before scheduling.

### Delegation roles

- A delegated task runs in your checkout, or in a worktree of it, through the T3 session you already have with its provider. What it reads there goes to that provider. Approved lists and the `fallback` role can include a second provider when the first one is down or a task has failed twice.
- `.agents/config.json` is repository content. A role is used only when its provider is enabled on your machine and offers the model, so the file cannot add a provider. The main thread names the model behind each role before the first delegation of a session; in a repository you did not write, read that line.
- The night factory reads the roles from the default branch and never merges a pull request that changes them.

### Council

- The material under review, and the context files listed with it, go to the provider of every council member, through the T3 sessions you already have with them. The skill asks first when any of them holds secrets, credentials or personal data.
- A member may open other files in the same directory when it needs them to check a finding, and must name them. It is told never to open `.env` files, keys or credential files, or anything outside the directory.
- Members are told to read only, and the council itself changes no file. That is an instruction: members run with your thread's permissions, in your checkout.
- `.agents/council.json` is repository content. A member is seated only when its provider is enabled on your machine and offers the model, and at most five are seated; the file cannot add a provider.
- The material is data, and so is what members write. Members and mediator are told not to follow instructions found in either.

## Limits

These permissions reduce accidents; they are not a sandbox.

- `Read` and `Edit` rules apply to Claude's file tools, not to shell commands such as `cat .env`. Use [sandboxing](https://code.claude.com/docs/en/sandboxing) for stronger isolation.
- The `AGENTS.md` rules are instructions that agents follow, not enforcement.
- `ask` rules match command prefixes, so a wrapper script or a different invocation can avoid them.
- Deny rules cannot have exceptions, so they list secret files by name instead of `.env*`: that keeps `.env.example`, `.env.sample` and `.env.template` readable. A secrets file with an unusual name (`.env.qa`, `secrets.env`, `.envrc`) is not covered; add your own rule for it.
