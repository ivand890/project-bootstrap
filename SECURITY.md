# Security

## Report a vulnerability

Use [private vulnerability reporting](https://github.com/ivand890/project-bootstrap/security/advisories/new) instead of a public issue.

## What it writes

| Location | When | Content |
|---|---|---|
| `<project>/.claude/settings.json` | Always | Enabled plugins, marketplaces, ask/deny rules. Merged, nothing is deleted; `--without` sets a plugin to `false` |
| `<project>/CLAUDE.md` | Always | One block between markers |
| `<project>/t3.json` | T3 only, if absent | The project scripts |
| `~/.codex/config.toml` | `orchestrated` only, unless `--no-trust` | The project as `trusted`. A `trust_level` you set yourself is never changed |
| `~/.config/init-project/ready` | Always | The project path |
| Claude Code plugins and T3 project | As shown in the plan | Project-scope plugins and registered scripts |

It sends nothing anywhere except the downloads made by `claude plugin install` and by your package manager. It never commits.

## Trust model

**Repository contents are untrusted input.** Bootstrapping a repository you cloned means trusting code you may not have read:

- Install and dev commands come from the repository. `t3.json` commands are arbitrary, and package install hooks run during installation. With T3, the install script then runs on every new worktree.
- `trusted` in Codex widens what Codex may do in that folder.

The skill therefore shows the plan and every command before acting, and asks for confirmation. `--yes` and `assumeYes` remove that safeguard; use them only for repositories you trust. The SessionStart hook is read-only, and filters repository-declared tool names and plugin ids so that repository text cannot inject instructions through it.

## Limits

These permissions reduce accidents; they are not a sandbox.

- `Read` and `Edit` rules apply to Claude's file tools, not to shell commands such as `cat .env`. Use [sandboxing](https://code.claude.com/docs/en/sandboxing) for stronger isolation.
- The `CLAUDE.md` rules are instructions that agents follow, not enforcement.
- `ask` rules match command prefixes, so a wrapper script or a different invocation can avoid them.
- Deny rules cannot have exceptions, so they list secret files by name instead of `.env*`: that keeps `.env.example`, `.env.sample` and `.env.template` readable. A secrets file with an unusual name (`.env.qa`, `secrets.env`, `.envrc`) is not covered; add your own rule for it.
