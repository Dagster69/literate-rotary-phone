@echo off
rem TEST RUN: retries just two films (Gamer and WALKING_TALL) with MakeMKV. Close MakeMKV and Excel first.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& '%~dp0Retry-WithMakeMKV.ps1' -Only 'Gamer','WALKING_TALL'"
echo.
pause
