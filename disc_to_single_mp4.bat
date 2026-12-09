@echo off
setlocal
rem ------------------------------------------------------------------
rem  Joins every .VOB in a disc folder (in disc order) into ONE .mp4
rem  and ONE .mov of the same quality.
rem
rem  Quality: 50 fps deinterlace (bwdif), x264 slow preset, CRF 17,
rem  AAC 256k. The .mov is repackaged from the .mp4 with no re-encode.
rem
rem  Use: drag the disc folder (e.g. F:\DVD_Recovery\Disc1) onto this
rem  file, OR copy this file into the disc folder and double-click.
rem  Output: <FolderName>.mp4 and .mov inside that folder.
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
echo Converting to "%DISC%.mp4" ... this can take a long time.
echo.

ffmpeg -hide_banner -fflags +genpts -f concat -safe 0 -i vob_list.txt -sn -dn -vf bwdif=1 -c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p -c:a aac -b:a 256k -ac 2 -movflags +faststart "%DISC%.mp4"
if errorlevel 1 (
  echo.
  echo ffmpeg reported an error - see the messages above. Removing the incomplete MP4.
  if exist "%DISC%.mp4" del "%DISC%.mp4"
  pause
  exit /b 1
)

del vob_list.txt

echo.
echo Making the MOV copy - no re-encode.
ffmpeg -hide_banner -i "%DISC%.mp4" -c copy -movflags +faststart "%DISC%.mov"
if errorlevel 1 (
  echo The MOV step failed. Removing the incomplete MOV.
  if exist "%DISC%.mov" del "%DISC%.mov"
  pause
  exit /b 1
)

echo.
echo Done: %CD%\%DISC%.mp4 and .mov
where ffprobe >nul 2>&1 && (
  for /f "delims=" %%D in ('ffprobe -v error -show_entries format^=duration -sexagesimal -of default^=nw^=1:nk^=1 "%DISC%.mp4"') do echo Length: %%D
)
pause
