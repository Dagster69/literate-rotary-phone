@echo off
rem TEST: retries ROGUE_ONE and SOURCE_CODE with MakeMKV, keeping video, all audio and ENGLISH subtitles only.
rem Close MakeMKV and Excel first.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& '%~dp0Retry-WithMakeMKV.ps1' -EnglishSubtitles -Only 'ROGUE_ONE','SOURCE_CODE'"
echo.
pause
