@echo off
setlocal
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "$p = Get-AppxPackage -Name 'OpenAI.Codex' | Sort-Object Version -Descending | Select-Object -First 1; if ($p) { Join-Path $p.InstallLocation 'app\resources\codex.exe' }"`) do set "CODEX_EXE=%%i"
if not defined CODEX_EXE set "CODEX_EXE=%USERPROFILE%\.codex\.sandbox-bin\codex.exe"
if not exist "%CODEX_EXE%" (
  echo [codex.cmd] codex.exe not found.>&2
  exit /b 1
)
"%CODEX_EXE%" %*
exit /b %ERRORLEVEL%
