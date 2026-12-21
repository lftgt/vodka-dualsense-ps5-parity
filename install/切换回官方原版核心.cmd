@echo off
rem Switch the VODKA launcher back to the official core. Close the launcher and the game first.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0core-switch.ps1" official
echo.
pause
