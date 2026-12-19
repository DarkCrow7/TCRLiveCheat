param(
    [string]$GameWin64 = 'C:\Program Files (x86)\Steam\steamapps\common\Total Conflict Resistance\TotalConflictResistance\Binaries\Win64'
)

$ErrorActionPreference = 'Stop'
$modSrc = Join-Path $PSScriptRoot '..\mod'
$modDst = Join-Path $GameWin64 'ue4ss\Mods\TCRLiveCheat'
$ipcDir = Join-Path $env:LOCALAPPDATA 'TotalConflictResistance\TCRLiveCheat'

if (-not (Test-Path (Join-Path $GameWin64 'TotalConflictResistance-Win64-Shipping.exe'))) {
    throw "Game executable not found at: $GameWin64"
}
if (-not (Test-Path (Join-Path $GameWin64 'ue4ss\UE4SS.dll'))) {
    throw "UE4SS is not installed at: $GameWin64\ue4ss"
}

New-Item -ItemType Directory -Force -Path $ipcDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $modDst 'Scripts') | Out-Null
Copy-Item -Path (Join-Path $modSrc 'scripts\main.lua') -Destination (Join-Path $modDst 'Scripts\main.lua') -Force
Copy-Item -Path (Join-Path $modSrc 'enabled.txt') -Destination (Join-Path $modDst 'enabled.txt') -Force

Write-Host "Deployed TCRLiveCheat to $modDst"
Write-Host "IPC/dump directory ready at $ipcDir"
