# Workflow

## Priority Order

1. Use `.copilot/repo-map.md` as the source of truth.
2. Use scripts for scanning.
3. Open only narrow file ranges when editing requires source context.
4. Patch surgically.
5. Refresh the map after edits.

## First Run

If `.copilot/repo-map.md` is missing or empty:

```sh
./scripts/build-repo-map.sh
```

PowerShell:

```powershell
.\scripts\build-repo-map.ps1
```

Do not inspect the repository manually first. The build script creates the map with folder roles, type/API signatures, Razor parameters, SQL schema cache, conventions, and per-file freshness data.

## Subsequent Runs

Start from `.copilot/repo-map.md`.

Use it to answer:

- Where is type/member/component/query/table X?
- What is the public signature of Y?
- What parameters does a Razor component accept?
- What columns/keys does table T have?
- Where do SQL queries live?
- What DI/test/naming conventions are visible?

Run update only when relevant files changed or freshness is uncertain:

```sh
./scripts/update-repo-map.sh
```

PowerShell:

```powershell
.\scripts\update-repo-map.ps1
```

The update script refreshes changed/deleted file entries only. It must not re-scan unchanged files.

## Locating Code

Never read a whole file or repo for a small change.

Use:

```sh
./scripts/find.sh "SymbolOrText"
```

PowerShell:

```powershell
.\scripts\find.ps1 "SymbolOrText"
```

Then read only the needed line range plus a few surrounding lines.

Prefer map lookups for signatures and schema. Use source reads only when implementation details are required for the requested edit.

## Editing

Make the smallest viable patch.

Rules:

- Edit specific line ranges.
- Do not rewrite or re-emit whole files.
- Do not reformat untouched code.
- Preserve local style, naming, nullability, async conventions, and dependency injection patterns.
- Avoid new abstractions unless they remove real repeated complexity.
- Do not open generated, bin, obj, coverage, publish, or package folders unless the user specifically asks.

After touching code/schema files, refresh the changed entries:

```sh
./scripts/update-repo-map.sh path/to/file1.cs path/to/file2.sql
```

PowerShell:

```powershell
.\scripts\update-repo-map.ps1 path\to\file1.cs path\to\file2.sql
```

## Validation

Run the narrowest meaningful validation:

- For C#: targeted `dotnet test`, `dotnet build`, or project-specific command.
- For SQL: syntax/check scripts if present.
- For Blazor: build/test the affected project when practical.

Do not run broad validations unless the change has broad risk or no narrower command exists.
