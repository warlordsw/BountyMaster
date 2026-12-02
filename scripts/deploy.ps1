# Deploy BountyMaster from repo root -> WoW: Forever AddOns (auto-detects _forever_ folder)
$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Source = Join-Path $RepoRoot "BountyMaster"

$Candidates = @(
    "E:\wow forever\World of Warcraft\_forever_",
    "C:\Program Files (x86)\World of Warcraft\_forever_",
    "C:\Program Files\World of Warcraft\_forever_",
    "D:\World of Warcraft\_forever_",
    "E:\World of Warcraft\_forever_"
)
$WowRoot = $Candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $WowRoot) {
    throw "WoW _forever_ folder not found. Edit scripts/deploy.ps1 with your _forever_ path."
}
$Target = Join-Path $WowRoot "Interface\AddOns\BountyMaster"

if (-not (Test-Path $Source)) {
    throw "Source folder not found: $Source"
}
if (Test-Path $Target) {
    Remove-Item -Recurse -Force $Target
}
Copy-Item -Recurse -Force $Source $Target
Write-Host "Deployed BountyMaster cleanly to: $Target" -ForegroundColor Green
