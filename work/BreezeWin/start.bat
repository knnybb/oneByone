@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" %*
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" (
  echo.
  echo Breeze Windows TTS failed to start. Check %%TEMP%%\breeze-win-server.err.log
  pause
)
exit /b %EXIT_CODE%
