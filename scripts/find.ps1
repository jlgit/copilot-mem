param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Query,

    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Paths
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command rg -ErrorAction SilentlyContinue)) {
    throw "ripgrep (rg) is required"
}

if (-not $Paths -or $Paths.Count -eq 0) {
    $Paths = @(".")
}

rg -n --context 2 --smart-case --hidden `
    -g "!bin/**" -g "!obj/**" -g "!node_modules/**" -g "!packages/**" -g "!publish/**" -g "!coverage/**" `
    $Query @Paths | Select-Object -First 240
