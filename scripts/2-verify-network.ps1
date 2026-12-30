[CmdletBinding()]
param(
    [int]$Port = 7890,
    [switch]$CheckLogs,
    [switch]$SkipUpload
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

if (-not $SkipUpload) {
    Write-Output '=== 5. Upload Blackhole Check (1 MB & 2 MB POST) ==='
    foreach ($sizeKb in @(1024, 2048)) {
        $tmpFile = Join-Path ([IO.Path]::GetTempPath()) ("agy-upload-test-" + $sizeKb + "k-" + [guid]::NewGuid().ToString('N') + ".bin")
        try {
            $bytes = New-Object byte[] ($sizeKb * 1024)
            [IO.File]::WriteAllBytes($tmpFile, $bytes)
            $res = curl.exe --max-time 20 -s -o NUL -X POST -H "Content-Type: application/octet-stream" --data-binary "@$tmpFile" -w "%{http_code}|%{time_total}|%{speed_upload}|%{errormsg}" -x $proxy https://speed.cloudflare.com/__up
            $parts = $res -split '\|', 4
            $mbps = 0
            $bps = 0.0
            if ($parts.Count -ge 3 -and [double]::TryParse($parts[2], [ref]$bps)) {
                $mbps = [Math]::Round(($bps * 8 / 1000000), 2)
            }
            Write-Output ("UPLOAD {0}KB code={1} total={2}s speed={3}Mbps err={4}" -f $sizeKb, $parts[0], $parts[1], $mbps, $parts[3])
        } finally {
            if (Test-Path $tmpFile) { Remove-Item -Force $tmpFile -ErrorAction SilentlyContinue }
        }
    }
}

if ($CheckLogs) {
    Write-Output '=== 6. Antigravity Log Check (last 200 lines) ==='
    $logFile = Join-Path $env:APPDATA 'Antigravity\logs\language_server.log'
    if (Test-Path $logFile) {
        $hits = Get-Content -Tail 200 $logFile | Select-String -Pattern 'Detected location: CN|USER_LOCATION|HTTP 400|TLS handshake timeout|actively refused|stream idle timeout'
        if ($hits) {
            $hits | Select-Object -Last 10 | ForEach-Object { $_.Line }
        } else {
            Write-Output '[OK] No CN location block, HTTP 400, TLS timeout, stream idle timeout, or connection refusal found in last 200 log lines.'
        }
    } else {
        Write-Output "Log file not found: $logFile"
    }
}
