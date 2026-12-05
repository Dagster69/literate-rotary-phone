@echo off
rem Drag one or more DVD folders (each containing VIDEO_TS) onto this file. Needs HandBrakeCLI.exe.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Encode-DroppedDvds.ps1" %*
echo.
pause
