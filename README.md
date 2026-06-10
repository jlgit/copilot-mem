# Copilot Token Minimizer

`copilot-token-minimizer` is an agent skill for GitHub Copilot CLI focused on reducing token usage while working on C#, Blazor, Razor, ASP.NET, EF Core, and SQL projects.

The skill is designed for projects where Copilot would normally waste tokens by repeatedly reading large files, rescanning the same type signatures, reopening SQL schema files, and writing verbose replies.

## What It Does

This skill makes Copilot work from a compact repository map instead of rereading the whole codebase.

It provides:

- A tiny `SKILL.md` dispatcher that is cheap to load.
- Deferred reference docs that are loaded only when needed.
- Shell and PowerShell scripts that scan the repo outside the model context.
- A generated `.copilot/repo-map.md` cache containing type signatures, Razor parameters, SQL schema clues, project layout, conventions, and file freshness metadata.
- Incremental map updates that refresh only changed files.
- A minimal output contract that forces short replies.

## Why It Saves Tokens

Without this skill, Copilot may repeatedly read:

- Entire C# services, repositories, controllers, and models.
- Razor components and code-behind files.
- EF Core DbContexts, migrations, and model snapshots.
- SQL scripts, views, stored procedures, and query files.
- Test projects and project files.

With this skill, Copilot should first consult `.copilot/repo-map.md`, use `scripts/find.*` for exact lookups, and open only the small line ranges needed for edits.

Typical savings:

- First repo task: about 70-85%.
- Repeated small edits: about 85-95%.
- Signature or schema lookup: about 80-95%.
- Final response tokens: about 80-95%.

## Directory Structure

```text
copilot-token-minimizer/
├── SKILL.md
├── README.md
├── references/
│   ├── workflow.md
│   └── output-contract.md
└── scripts/
    ├── build-repo-map.sh
    ├── build-repo-map.ps1
    ├── update-repo-map.sh
    ├── update-repo-map.ps1
    ├── find.sh
    └── find.ps1
```

## Requirements

- GitHub Copilot CLI with agent skills support.
- `ripgrep` available as `rg`.
- POSIX shell for `.sh` scripts, or PowerShell for `.ps1` scripts.

The shell scripts are executable in this copy. If needed, run:

```sh
chmod +x scripts/*.sh
```

## Install for One Repository

Use a project skill when you want this behavior only in one repo.

From the repository root:

```sh
mkdir -p .github/skills
cp -R /path/to/copilot-token-minimizer .github/skills/
```

Alternative project-skill locations supported by Copilot CLI:

```text
.github/skills/copilot-token-minimizer
.claude/skills/copilot-token-minimizer
.agents/skills/copilot-token-minimizer
```

Start Copilot CLI from the repo:

```sh
copilot
```

If Copilot CLI is already running:

```text
/skills reload
```

Check that Copilot sees the skill:

```text
/skills info copilot-token-minimizer
```

## Install for All Repositories

Use a personal skill when you want this behavior available across projects.

```sh
mkdir -p ~/.copilot/skills
cp -R /path/to/copilot-token-minimizer ~/.copilot/skills/
```

Alternative personal-skill location supported by Copilot CLI:

```text
~/.agents/skills/copilot-token-minimizer
```

Then restart Copilot CLI or run:

```text
/skills reload
```

Verify:

```text
/skills info copilot-token-minimizer
```

## Using the Skill

Copilot should auto-select the skill when your task mentions C#, Blazor, Razor, ASP.NET, EF Core, SQL, schema, migrations, queries, repositories, services, controllers, components, or tests.

To force it explicitly:

```text
Use the /copilot-token-minimizer skill to update the auth query without rereading the whole repo.
```

For a new repo or a repo without a map, Copilot should run:

```sh
./scripts/build-repo-map.sh
```

Or on Windows:

```powershell
.\scripts\build-repo-map.ps1
```

After code or SQL changes, Copilot should run:

```sh
./scripts/update-repo-map.sh path/to/changed-file.cs
```

Or:

```powershell
.\scripts\update-repo-map.ps1 path\to\changed-file.cs
```

For locating exact symbols or SQL text:

```sh
./scripts/find.sh "AuthService"
```

Or:

```powershell
.\scripts\find.ps1 "AuthService"
```

## Expected Behavior

When this skill is active, Copilot should:

- Read `.copilot/repo-map.md` first.
- Avoid opening whole files for small changes.
- Use `find.*` before reading source.
- Read only small line ranges around relevant symbols.
- Patch only the affected lines.
- Refresh the repo map after edits.
- Reply with a terse summary instead of long narration.

## Safety Note

This skill includes scripts. Copilot may ask before running shell or PowerShell commands unless you configure tool permissions separately.

Only pre-approve shell execution for skills you have reviewed and trust.

## References

- GitHub Docs: Adding agent skills for GitHub Copilot CLI: https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-skills
