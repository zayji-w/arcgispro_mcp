@echo off
setlocal
set "engine=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "engine=%ProgramFiles%\PowerShell\7\pwsh.exe"
"%engine%" -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0scripts\upgrade.ps1"
set "result=%errorlevel%"
if not "%result%"=="0" echo Upgrade failed. Read the error above before retrying.
pause
exit /b %result%
