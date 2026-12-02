# Deploy BountyMaster from C:\Bounty Master\BountyMaster -> WoW: Forever AddOns
$ErrorActionPreference = "Stop"
$Source = "C:\Bounty Master\BountyMaster"
$Target = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\BountyMaster"

if (-not (Test-Path $Source)) {
    throw "Source folder not found: $Source"
}
if (Test-Path $Target) {
    Remove-Item -Recurse -Force $Target
}
Copy-Item -Recurse -Force $Source $Target
Write-Host "Deployed BountyMaster cleanly to: $Target" -ForegroundColor Green
