@echo off
setlocal
rem ------------------------------------------------------------------
rem  Turns an IsoBuster disc image (.ibq) or a .vro file from an
rem  unfinalised or VR-mode camcorder DVD into ONE .mp4 and ONE .mov.
rem  ffmpeg reads straight through the raw data, finds the video and
rem  skips the small menu/index files.
rem
rem  Quality: 50 fps deinterlace (bwdif), x264 slow preset, CRF 17,
rem  AAC 256k. The .mov is the same video and audio repackaged with no
rem  second re-encode, so both files are identical in quality.
rem
rem  Use: drag the .ibq or .vro file (or several) onto this file.
rem  Output: same name as the input, in the same folder.
rem ------------------------------------------------------------------

if "%~1"=="" (
  echo Drag one or more .ibq or .vro files onto this file.
  pause
  exit /b 1
)

where ffmpeg >nul 2>&1
if errorlevel 1 (
  echo ffmpeg was not found. Install it or add it to PATH, then try again.
  pause
  exit /b 1
)

:next
if "%~1"=="" goto finished
set "SRC=%~f1"
set "OUT=%~dpn1.mp4"
set "MOV=%~dpn1.mov"
echo.
echo ==================================================================
echo  Input : %SRC%
echo  MP4   : %OUT%
echo  MOV   : %MOV%
echo ==================================================================

if exist "%OUT%" goto domov

ffmpeg -hide_banner -probesize 200M -analyzeduration 200M -fflags +genpts+discardcorrupt -err_detect ignore_err -f mpeg -i "%SRC%" -sn -dn -vf bwdif=1 -c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p -c:a aac -b:a 256k -ac 2 -movflags +faststart "%OUT%"
if errorlevel 1 (
  echo ffmpeg reported an error - see the messages above. Removing the incomplete MP4.
  if exist "%OUT%" del "%OUT%"
  goto shift
)
for /f "delims=" %%D in ('ffprobe -v error -show_entries format^=duration -sexagesimal -of default^=nw^=1:nk^=1 "%OUT%" 2^>nul') do echo MP4 length: %%D

:domov
if exist "%MOV%" (
  echo MOV already exists - skipping it.
  goto shift
)
echo.
echo Making the MOV copy - no re-encode, takes a minute or two.
ffmpeg -hide_banner -i "%OUT%" -c copy -movflags +faststart "%MOV%"
if errorlevel 1 (
  echo The MOV step failed. Removing the incomplete MOV.
  if exist "%MOV%" del "%MOV%"
  goto shift
)
for /f "delims=" %%D in ('ffprobe -v error -show_entries format^=duration -sexagesimal -of default^=nw^=1:nk^=1 "%MOV%" 2^>nul') do echo MOV length: %%D

:shift
shift
goto next

:finished
echo.
echo All done.
pause
