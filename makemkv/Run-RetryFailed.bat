@echo off
rem Retries every FAILED film (and a few cut-short ones) with MakeMKV. This can take many hours.
rem Close MakeMKV and Excel first. Good results are copied to the NAS; the originals are never changed.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Retry-WithMakeMKV.ps1"
echo.
pause
