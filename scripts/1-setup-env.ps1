[CmdletBinding()]
param(
    [int]$Port = 7890,
    [string]$ExtraNoProxy = '',
    [switch]$Undo
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)

if ($Undo) {
    foreach ($name in @('HTTP_PROXY', 'HTTPS_PROXY', 'NO_PROXY', 'GODEBUG')) {
        [Environment]::SetEnvironmentVariable($name, $null, 'User')
    }
    Write-Output '[OK] Removed user environment variables: HTTP_PROXY, HTTPS_PROXY, NO_PROXY, GODEBUG.'
    Get-ItemProperty -Path 'HKCU:\Environment' | Select-Object HTTP_PROXY, HTTPS_PROXY, NO_PROXY, GODEBUG
    exit 0
}

$proxyUrl = "http://127.0.0.1:$Port"
$noProxyItems = @('localhost', '127.0.0.1', '::1')
if (-not [string]::IsNullOrWhiteSpace($ExtraNoProxy)) {
    foreach ($item in ($ExtraNoProxy -split ',')) {
        $trimmed = $item.Trim()
        if ($trimmed -and ($noProxyItems -notcontains $trimmed)) {
            $noProxyItems += $trimmed
        }
    }
}
$noProxy = $noProxyItems -join ','

[Environment]::SetEnvironmentVariable('HTTP_PROXY',  $proxyUrl, 'User')
[Environment]::SetEnvironmentVariable('HTTPS_PROXY', $proxyUrl, 'User')
[Environment]::SetEnvironmentVariable('NO_PROXY',    $noProxy,  'User')
[Environment]::SetEnvironmentVariable('GODEBUG',     'tlsmlkem=0', 'User')

Write-Output '[OK] Configured Windows User environment variables (TUN-free + GODEBUG=tlsmlkem=0):'
Get-ItemProperty -Path 'HKCU:\Environment' | Select-Object HTTP_PROXY, HTTPS_PROXY, NO_PROXY, GODEBUG | Format-List
Write-Output 'Note: Fully quit Antigravity (including the system tray icon) and reopen it for changes to take effect.'
