@echo off
rem Double-click to try MakeMKV on the DVDs FFmpeg could not read.
rem Close the MakeMKV window first. Output goes to a folder on this PC, never the NAS.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Rip-WithMakeMKV.ps1"
echo.
pause
