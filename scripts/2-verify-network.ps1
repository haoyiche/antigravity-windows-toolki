[CmdletBinding()]
param(
    [int]$Port = 7890,
    [switch]$CheckLogs
)

$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$proxy = "http://127.0.0.1:$Port"

Write-Output '=== 1. User Environment Variables ==='
Get-ItemProperty -Path 'HKCU:\Environment' | Select-Object HTTP_PROXY, HTTPS_PROXY, NO_PROXY, GODEBUG | Format-List

Write-Output '=== 2. Proxy Exit IP ==='
curl.exe -s --max-time 10 -x $proxy -A 'Mozilla/5.0' https://api.ip.sb/geoip
Write-Output ''

Write-Output '=== 3. Google CloudCode 5x TLS Handshake ==='
1..5 | ForEach-Object {
    curl.exe --max-time 10 -s -o NUL -w "CC#$_ code=%{http_code} tls=%{time_appconnect}s total=%{time_total}s err=%{errormsg}`n" -x $proxy https://daily-cloudcode-pa.googleapis.com
}

Write-Output '=== 4. Gemini / OpenAI / ChatGPT / Direct Check ==='
curl.exe --max-time 10 -s -o NUL -w "GEMINI   code=%{http_code} tls=%{time_appconnect}s total=%{time_total}s err=%{errormsg}`n" -x $proxy https://gemini.google.com/
curl.exe --max-time 10 -s -o NUL -w "OPENAI   code=%{http_code} tls=%{time_appconnect}s total=%{time_total}s err=%{errormsg}`n" -x $proxy https://api.openai.com/v1/models
curl.exe --max-time 10 -s -o NUL -w "CHATGPT  code=%{http_code} tls=%{time_appconnect}s total=%{time_total}s err=%{errormsg}`n" -x $proxy https://chatgpt.com/
curl.exe --max-time 6  -s -o NUL -w "BAIDU    code=%{http_code} total=%{time_total}s err=%{errormsg}`n" -x $proxy http://www.baidu.com

if ($CheckLogs) {
    Write-Output '=== 5. Antigravity Log Check (last 200 lines) ==='
    $logFile = Join-Path $env:APPDATA 'Antigravity\logs\language_server.log'
    if (Test-Path $logFile) {
        $hits = Get-Content -Tail 200 $logFile | Select-String -Pattern 'Detected location: CN|USER_LOCATION|HTTP 400|TLS handshake timeout|actively refused'
        if ($hits) {
            $hits | Select-Object -Last 10 | ForEach-Object { $_.Line }
        } else {
            Write-Output '[OK] No CN location block, HTTP 400, TLS timeout, or connection refusal found in last 200 log lines.'
        }
    } else {
        Write-Output "Log file not found: $logFile"
    }
}
