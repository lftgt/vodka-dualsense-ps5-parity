@echo off
rem Switch the VODKA launcher to the PS5-parity core in this folder. Close the launcher and the game first.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0core-switch.ps1" parity
echo.
pause
