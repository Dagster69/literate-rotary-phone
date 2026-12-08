@echo off
setlocal
rem ------------------------------------------------------------------
rem  Joins every .VOB in a disc folder (in disc order) into ONE .mp4
rem  Use: drag the disc folder (e.g. G:\Cars Handbrake\Disc1) onto
rem  this file, OR copy this file into the disc folder and double-click.
rem  Output: <FolderName>.mp4 inside that folder (e.g. Disc1.mp4)
rem ------------------------------------------------------------------

if not "%~1"=="" (cd /d "%~1") else (cd /d "%~dp0")
for %%I in (.) do set "DISC=%%~nxI"

where ffmpeg >nul 2>&1
if errorlevel 1 (
  echo ffmpeg was not found. Install it or add it to PATH, then try again.
  pause
  exit /b 1
)

if exist "%DISC%.mp4" (
  echo "%DISC%.mp4" already exists in this folder. Delete or rename it first.
  pause
  exit /b 1
)

if exist vob_list.txt del vob_list.txt
set COUNT=0
echo Joining these files, in this order:
for /f "delims=" %%F in ('dir /b /on *.vob 2^>nul') do (
  echo file '%%F'>>vob_list.txt
  echo    %%F
  set /a COUNT+=1
)

if %COUNT%==0 (
  echo No .VOB files found in %CD%
  pause
  exit /b 1
)

echo.
echo Converting to "%DISC%.mp4" ... this can take a while.
echo.

ffmpeg -hide_banner -fflags +genpts -f concat -safe 0 -i vob_list.txt ^
  -map 0:v:0 -map 0:a:0? ^
  -vf yadif -c:v libx264 -preset medium -crf 20 -pix_fmt yuv420p ^
  -c:a aac -b:a 192k -ac 2 ^
  -movflags +faststart "%DISC%.mp4"

if errorlevel 1 (
  echo.
  echo ffmpeg reported an error - see the messages above.
  pause
  exit /b 1
)

del vob_list.txt
echo.
echo Done: %CD%\%DISC%.mp4
where ffprobe >nul 2>&1 && (
  for /f "delims=" %%D in ('ffprobe -v error -show_entries format^=duration -sexagesimal -of default^=nw^=1:nk^=1 "%DISC%.mp4"') do echo Length: %%D
)
pause
