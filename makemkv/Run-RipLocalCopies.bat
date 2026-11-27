@echo off
rem Double-click to run MakeMKV on DVD folders that were copied to F:\MakeMKV-copies.
rem Close the MakeMKV window first. Output goes to F:\MakeMKV-staging, never the NAS.
rem A folder that is missing is skipped.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& '%~dp0Rip-WithMakeMKV.ps1' -Sources 'F:\MakeMKV-copies\THE DICTATOR','F:\MakeMKV-copies\Matrix compilation' -OutRoot 'F:\MakeMKV-staging'"
echo.
pause
