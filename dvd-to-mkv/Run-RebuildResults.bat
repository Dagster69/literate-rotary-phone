@echo off
rem Double-click to add the results from the converter log to DvdToMkv_results.csv.
rem Close Excel first.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Rebuild-ResultsFromLog.ps1"
echo.
pause
