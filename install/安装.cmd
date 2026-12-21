@echo off
rem Install the PS5-parity core as a second VODKA core folder.
rem Close the VODKA launcher and the game before running this.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install\install-parity-core.ps1"
echo.
pause
