param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Paths
)

$ErrorActionPreference = "Stop"

$Root = (Get-Location).Path
$CopilotDir = Join-Path $Root ".copilot"
$MapDir = Join-Path $CopilotDir "repo-map.d"
$EntryDir = Join-Path $MapDir "entries"
$MetaFile = Join-Path $MapDir "files.tsv"
$Out = Join-Path $CopilotDir "repo-map.md"

if ((-not (Test-Path $Out)) -or (-not (Test-Path $MetaFile))) {
    & (Join-Path $PSScriptRoot "build-repo-map.ps1") $Root
    exit $LASTEXITCODE
}

if (-not (Get-Command rg -ErrorAction SilentlyContinue)) {
    throw "ripgrep (rg) is required"
}

function Get-Hash([string]$Path) {
    (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLowerInvariant()
}

function Get-MTime([string]$Path) {
    [int64]((Get-Item $Path).LastWriteTimeUtc - [datetime]"1970-01-01").TotalSeconds
}

function Safe-Name([string]$Path) {
    $Path -replace '[\\/:\s]', '_'
}

function Rel([string]$Path) {
    Resolve-Path -LiteralPath $Path | ForEach-Object {
        $_.Path.Substring($Root.Length).TrimStart('\','/')
    }
}

function Extract-Cs([string]$File, [string]$RelPath) {
    $lines = @("### $RelPath", "", "- Freshness: hash=$(Get-Hash $File) mtime=$(Get-MTime $File)")
    $pattern = '^\s*namespace\s+|^\s*(public|internal)\s+(sealed\s+|static\s+|abstract\s+|partial\s+)*(class|record|interface|struct|enum)\s+|^\s*public\s+.*\(|^\s*public\s+.*\{\s*get;|DbSet<|modelBuilder\.Entity<|HasKey\(|HasColumnType\(|ToTable\('
    rg -n --no-heading $pattern $File 2>$null | ForEach-Object { $lines += "- ${RelPath}:$_" }
    $lines + ""
}

function Extract-Razor([string]$File, [string]$RelPath) {
    $lines = @("### $RelPath", "", "- Freshness: hash=$(Get-Hash $File) mtime=$(Get-MTime $File)")
    $pattern = '@page|@namespace|@inherits|@inject|\[Parameter\]|\[CascadingParameter\]|public\s+.*\{\s*get;|EventCallback|RenderFragment'
    rg -n --no-heading $pattern $File 2>$null | ForEach-Object { $lines += "- ${RelPath}:$_" }
    $lines + ""
}

function Extract-Sql([string]$File, [string]$RelPath) {
    $lines = @("### $RelPath", "", "- Freshness: hash=$(Get-Hash $File) mtime=$(Get-MTime $File)")
    $pattern = 'create\s+table|alter\s+table|create\s+(or\s+alter\s+)?view|create\s+(or\s+alter\s+)?proc|primary\s+key|foreign\s+key|references\s+|^\s*\[[A-Za-z0-9_]+\]\s+\[[A-Za-z0-9_]+\]|^\s*[A-Za-z0-9_]+\s+(int|bigint|uniqueidentifier|nvarchar|varchar|datetime|datetime2|bit|decimal|numeric|money|float|date|text)'
    rg -n --no-heading -i $pattern $File 2>$null | ForEach-Object { $lines += "- ${RelPath}:$_" }
    $lines + ""
}

function Refresh-File([string]$File) {
    $relPath = Rel $File
    $entry = Join-Path $EntryDir "$(Safe-Name $relPath).md"

    if ($File.EndsWith(".cs")) {
        Extract-Cs $File $relPath | Set-Content -Encoding UTF8 $entry
    } elseif ($File.EndsWith(".razor")) {
        Extract-Razor $File $relPath | Set-Content -Encoding UTF8 $entry
    } elseif ($File.EndsWith(".sql")) {
        $entry = Join-Path $EntryDir "$(Safe-Name $relPath)._sql.md"
        Extract-Sql $File $relPath | Set-Content -Encoding UTF8 $entry
    }
}

$old = @{}
Get-Content $MetaFile | ForEach-Object {
    $p = $_ -split "`t"
    if ($p.Count -ge 4) { $old[$p[0]] = @{ Hash = $p[1]; Entry = $p[3] } }
}

if ($Paths -and $Paths.Count -gt 0) {
    $candidates = $Paths | Where-Object { Test-Path $_ } | ForEach-Object { (Resolve-Path $_).Path }
} else {
    $candidates = rg --files $Root -g "*.cs" -g "*.razor" -g "*.sql" -g "!bin/**" -g "!obj/**" -g "!node_modules/**" -g "!packages/**" -g "!publish/**" | Sort-Object
}

foreach ($file in $candidates) {
    $relPath = Rel $file
    $hash = Get-Hash $file
    if ((-not $old.ContainsKey($relPath)) -or $old[$relPath].Hash -ne $hash) {
        Refresh-File $file
    }
}

$meta = @()
foreach ($relPath in $old.Keys) {
    $file = Join-Path $Root $relPath
    if (Test-Path $file) {
        $entry = Join-Path $EntryDir "$(Safe-Name $relPath).md"
        if ($file.EndsWith(".sql")) {
            $entry = Join-Path $EntryDir "$(Safe-Name $relPath)._sql.md"
        }
        $meta += "$relPath`t$(Get-Hash $file)`t$(Get-MTime $file)`t$entry"
    } elseif ($old[$relPath].Entry) {
        Remove-Item -Force $old[$relPath].Entry -ErrorAction SilentlyContinue
    }
}

foreach ($file in $candidates) {
    $relPath = Rel $file
    if (-not ($meta | Where-Object { $_.StartsWith("$relPath`t") })) {
        $entry = Join-Path $EntryDir "$(Safe-Name $relPath).md"
        if ($file.EndsWith(".sql")) {
            $entry = Join-Path $EntryDir "$(Safe-Name $relPath)._sql.md"
        }
        $meta += "$relPath`t$(Get-Hash $file)`t$(Get-MTime $file)`t$entry"
    }
}

$meta = $meta | Sort-Object -Unique
$meta | Set-Content -Encoding UTF8 $MetaFile

$prefix = @()
foreach ($line in Get-Content $Out) {
    if ($line -eq "## Type & API Index") { break }
    $prefix += $line
}

$outLines = @()
$outLines += $prefix
$outLines += "## Type & API Index"
$outLines += ""
Get-ChildItem $EntryDir -Filter "*.md" | Sort-Object Name | ForEach-Object {
    $outLines += Get-Content $_.FullName
}

$outLines += "## SQL Schema Cache"
$outLines += ""
Get-ChildItem $EntryDir -Filter "*._sql.md" -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object {
    $outLines += Get-Content $_.FullName
}

$outLines += "## File Freshness"
$outLines += ""
$outLines += $meta | ForEach-Object {
    $p = $_ -split "`t"
    "- $($p[0]) hash=$($p[1]) mtime=$($p[2])"
}

$outLines | Set-Content -Encoding UTF8 $Out
Write-Output $Out
