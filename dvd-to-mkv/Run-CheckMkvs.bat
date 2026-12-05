@echo off
rem Double-click to check the MKVs of films marked CHECK (read-only). Close Excel first.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Check-Mkvs.ps1"
echo.
pause
