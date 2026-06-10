param(
    [string]$Root = (Get-Location).Path
)

$ErrorActionPreference = "Stop"

$CopilotDir = Join-Path $Root ".copilot"
$MapDir = Join-Path $CopilotDir "repo-map.d"
$EntryDir = Join-Path $MapDir "entries"
$MetaFile = Join-Path $MapDir "files.tsv"
$Out = Join-Path $CopilotDir "repo-map.md"

if (-not (Get-Command rg -ErrorAction SilentlyContinue)) {
    throw "ripgrep (rg) is required"
}

New-Item -ItemType Directory -Force -Path $EntryDir | Out-Null
Remove-Item -Recurse -Force $EntryDir
New-Item -ItemType Directory -Force -Path $EntryDir | Out-Null

function Get-Hash([string]$Path) {
    (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLowerInvariant()
}

function Get-MTime([string]$Path) {
    [int64]((Get-Item $Path).LastWriteTimeUtc - [datetime]"1970-01-01").TotalSeconds
}

function Safe-Name([string]$Path) {
    $Path -replace '[\\/:\s]', '_'
}

function Role-For([string]$Name) {
    switch -Regex ($Name) {
        'Tests?$|^tests?$' { "tests"; break }
        'Api|Web|Server' { "web/api host"; break }
        'Client|Blazor' { "Blazor/client UI"; break }
        'Data|Persistence|Repositor' { "data access"; break }
        'Domain|Core' { "domain/core"; break }
        'Services?' { "services"; break }
        'Migrations?' { "database migrations"; break }
        default { "project/folder" }
    }
}

function Rel([string]$Path) {
    Resolve-Path -LiteralPath $Path | ForEach-Object {
        $_.Path.Substring($Root.Length).TrimStart('\','/')
    }
}

function Extract-Cs([string]$File, [string]$RelPath) {
    $lines = @()
    $lines += "### $RelPath"
    $lines += ""
    $lines += "- Freshness: hash=$(Get-Hash $File) mtime=$(Get-MTime $File)"
    $pattern = '^\s*namespace\s+|^\s*(public|internal)\s+(sealed\s+|static\s+|abstract\s+|partial\s+)*(class|record|interface|struct|enum)\s+|^\s*public\s+.*\(|^\s*public\s+.*\{\s*get;|DbSet<|modelBuilder\.Entity<|HasKey\(|HasColumnType\(|ToTable\('
    $matches = rg -n --no-heading $pattern $File 2>$null
    foreach ($m in $matches) { $lines += "- ${RelPath}:$m" }
    $lines += ""
    $lines
}

function Extract-Razor([string]$File, [string]$RelPath) {
    $lines = @()
    $lines += "### $RelPath"
    $lines += ""
    $lines += "- Freshness: hash=$(Get-Hash $File) mtime=$(Get-MTime $File)"
    $pattern = '@page|@namespace|@inherits|@inject|\[Parameter\]|\[CascadingParameter\]|public\s+.*\{\s*get;|EventCallback|RenderFragment'
    $matches = rg -n --no-heading $pattern $File 2>$null
    foreach ($m in $matches) { $lines += "- ${RelPath}:$m" }
    $lines += ""
    $lines
}

function Extract-Sql([string]$File, [string]$RelPath) {
    $lines = @()
    $lines += "### $RelPath"
    $lines += ""
    $lines += "- Freshness: hash=$(Get-Hash $File) mtime=$(Get-MTime $File)"
    $pattern = 'create\s+table|alter\s+table|create\s+(or\s+alter\s+)?view|create\s+(or\s+alter\s+)?proc|primary\s+key|foreign\s+key|references\s+|^\s*\[[A-Za-z0-9_]+\]\s+\[[A-Za-z0-9_]+\]|^\s*[A-Za-z0-9_]+\s+(int|bigint|uniqueidentifier|nvarchar|varchar|datetime|datetime2|bit|decimal|numeric|money|float|date|text)'
    $matches = rg -n --no-heading -i $pattern $File 2>$null
    foreach ($m in $matches) { $lines += "- ${RelPath}:$m" }
    $lines += ""
    $lines
}

$files = rg --files $Root -g "*.cs" -g "*.razor" -g "*.sql" -g "!bin/**" -g "!obj/**" -g "!node_modules/**" -g "!packages/**" -g "!publish/**" | Sort-Object
$meta = @()

foreach ($file in $files) {
    $relPath = Rel $file
    $entry = Join-Path $EntryDir "$(Safe-Name $relPath).md"

    if ($file.EndsWith(".cs")) {
        Extract-Cs $file $relPath | Set-Content -Encoding UTF8 $entry
    } elseif ($file.EndsWith(".razor")) {
        Extract-Razor $file $relPath | Set-Content -Encoding UTF8 $entry
    } elseif ($file.EndsWith(".sql")) {
        $entry = Join-Path $EntryDir "$(Safe-Name $relPath)._sql.md"
        Extract-Sql $file $relPath | Set-Content -Encoding UTF8 $entry
    }

    $meta += "$relPath`t$(Get-Hash $file)`t$(Get-MTime $file)`t$entry"
}

$meta | Set-Content -Encoding UTF8 $MetaFile

$outLines = @()
$outLines += "# Repo Map"
$outLines += ""
$outLines += "Generated: $((Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ"))"
$outLines += ""
$outLines += "## Folder Tree"
$outLines += ""

Get-ChildItem -Directory -Recurse -Path $Root |
    Where-Object { $_.FullName -notmatch '\\(\.git|bin|obj|node_modules|packages|publish)(\\|$)' } |
    ForEach-Object {
        $relPath = $_.FullName.Substring($Root.Length).TrimStart('\','/')
        if (($relPath -split '[\\/]').Count -le 3) {
            $depth = (($relPath -split '[\\/]').Count - 1)
            $indent = " " * ($depth * 2)
            $outLines += "$indent- $relPath/ ($(Role-For $_.Name))"
        }
    }

$outLines += ""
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

$outLines += "## Conventions"
$outLines += ""
$outLines += "- Projects: $((rg --files $Root -g '*.csproj' -g '!bin/**' -g '!obj/**') -join ', ')"
$outLines += "- DI registrations:"
$outLines += (rg -n --no-heading 'AddScoped|AddTransient|AddSingleton|TryAdd|Configure<|AddDbContext|AddHttpClient' $Root -g "*.cs" -g "!bin/**" -g "!obj/**" 2>$null | Select-Object -First 80 | ForEach-Object { "  - " + $_.Substring($Root.Length).TrimStart('\','/') })
$outLines += "- Error handling:"
$outLines += (rg -n --no-heading 'try\s*\{|catch\s*\(|ILogger|LogError|Problem\(|Results\.Problem|throw new' $Root -g "*.cs" -g "!bin/**" -g "!obj/**" 2>$null | Select-Object -First 80 | ForEach-Object { "  - " + $_.Substring($Root.Length).TrimStart('\','/') })
$outLines += "- Test layout:"
$outLines += (rg --files $Root -g "*Test*.cs" -g "*Tests*.cs" -g "!bin/**" -g "!obj/**" 2>$null | Select-Object -First 80 | ForEach-Object { "  - " + $_.Substring($Root.Length).TrimStart('\','/') })
$outLines += ""
$outLines += "## File Freshness"
$outLines += ""
$outLines += $meta | Sort-Object | ForEach-Object {
    $p = $_ -split "`t"
    "- $($p[0]) hash=$($p[1]) mtime=$($p[2])"
}

$outLines | Set-Content -Encoding UTF8 $Out
Write-Output $Out
