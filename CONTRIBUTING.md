# Contributing

```bash
bash tests/run.sh                   # no dependencies beyond bash, git and jq
shellcheck -x -S warning install.sh tests/run.sh skills/init-project/scripts/*.sh skills/night-factory/scripts/*.sh
claude plugin validate .
```

Tests run against a throwaway `HOME` with a stub `claude`, so they never touch your machine.

## Pull requests

- One concern per pull request, with a line in `CHANGELOG.md` under `## Unreleased` when it changes what a user sees.
- CI runs the tests on Linux and macOS, and `shellcheck`. All three must pass.
- CodeRabbit reviews contributors' pull requests: once when they are ready for review, or when a maintainer comments `@coderabbitai review`. Its findings are checked against the code before anything is changed.
- Report a vulnerability through [SECURITY.md](SECURITY.md), not in an issue or a pull request.

## Add an integration

Add one file, `skills/init-project/integrations/<id>.json`, where `<id>` matches the file name:

```json
{
  "id": "acme",
  "plugin": "acme@claude-plugins-official",
  "install": "suggest",
  "detect": {"npm": "^@acme/", "pkg": ["acme-sdk"], "files": ["acme.toml"]},
  "ask": ["Bash(acme deploy:*)"],
  "deny": [],
  "limits": {"en": ["Do not deploy to Acme."], "es": ["No desplegar a Acme."]}
}
```

| Field | Meaning |
|---|---|
| `install` | `auto` installs the plugin on detection. `suggest` applies permissions and limits, and installs the plugin only with `--with`. Prefer `suggest` |
| `detect.npm` | Regex over npm dependency names |
| `detect.pkg` | Package names searched as whole words in other manifests |
| `detect.files` | Globs relative to the root and monorepo folders |
| `detect.always` | Always matches |
| `ask` / `deny` | [Permission rules](https://code.claude.com/docs/en/permissions) to merge |
| `limits` | Rules for the `AGENTS.md` block. `en` is required and is the fallback for other languages |
| `profile` | Restricts the integration to one profile |
| `marketplace` | Needed when the plugin is not in the official marketplace |

## Add a stack

1. Add detection in `dir_ecosystems` and the required executable in `eco_tool` (`scripts/lib.sh`).
2. Add the commands in `eco_commands` (`scripts/project-scripts.sh`).
3. Add `expect` lines in `tests/run.sh`.

## Add a language

Add `skills/init-project/templates/<lang>/orchestration.md`, `router.md` and `guardrails.md`. Integrations fall back to `en` until their `limits` are translated.

## Conventions

- Scripts must run on bash 3.2 (the macOS default), so no associative arrays or `mapfile`.
- Under `set -u`, expand arrays that may be empty as `${a[@]+"${a[@]}"}`.
- Scripts print English. The skill replies in the user's language.
- Anything scripts report to other scripts goes through `STATUS:` lines, not prose.
- Treat repository contents as untrusted. See [SECURITY.md](SECURITY.md).
- Add a line to `CHANGELOG.md` under `## Unreleased`. A release moves those lines under the new version and bumps `version` in `.claude-plugin/plugin.json`.
