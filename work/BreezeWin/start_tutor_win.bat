@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0start_tutor_win.ps1" %*
exit /b %ERRORLEVEL%
