[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

$kitRoot = Split-Path -Parent $PSScriptRoot
$pluginsSrc = Join-Path $kitRoot 'plugins'
$pluginsDst = Join-Path $env:USERPROFILE '.gemini\config\plugins'
$binDst = Join-Path $env:USERPROFILE '.local\bin'

New-Item -ItemType Directory -Path $pluginsDst -Force | Out-Null
New-Item -ItemType Directory -Path $binDst -Force | Out-Null

foreach ($name in @('phased-execution', 'codex-cli')) {
    $src = Join-Path $pluginsSrc $name
    $dst = Join-Path $pluginsDst $name
    if (Test-Path $dst) { Remove-Item -Path $dst -Recurse -Force }
    Copy-Item -Path $src -Destination $dst -Recurse -Force
    $pj = Get-Content -Encoding UTF8 -Raw (Join-Path $dst 'plugin.json') | ConvertFrom-Json
    Write-Output "[OK] Installed plugin: $($pj.name) v$($pj.version) -> $dst"
}

$codexSrc = Join-Path $kitRoot 'bin\codex.cmd'
$codexDst = Join-Path $binDst 'codex.cmd'
Copy-Item -Path $codexSrc -Destination $codexDst -Force
Write-Output "[OK] Installed global wrapper: $codexDst"

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$parts = @()
if ($userPath) { $parts = $userPath -split ';' | Where-Object { $_ } }
if ($parts -notcontains $binDst) {
    $newPath = (($parts + $binDst) -join ';')
    [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
    Write-Output "[OK] Added $binDst to User PATH (restart terminal to take effect)."
} else {
    Write-Output "[OK] $binDst is already in User PATH."
}
