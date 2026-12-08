@echo off
setlocal
rem ------------------------------------------------------------------
rem  Turns an IsoBuster disc image (.ibq) of an unfinalised camcorder
rem  DVD-RW into ONE .mp4, without needing IsoBuster Pro to extract.
rem  ffmpeg reads straight through the raw disc data, finds the video
rem  and skips the small menu/index files in between.
rem
rem  Use: drag the .ibq file (or several) onto this file.
rem  Output: same name, .mp4, in the same folder as the .ibq
rem ------------------------------------------------------------------

if "%~1"=="" (
  echo Drag one or more .ibq image files onto this file.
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
echo.
echo ==================================================================
echo  Image : %SRC%  (%~z1 bytes)
echo  Output: %OUT%
echo ==================================================================

if exist "%OUT%" (
  echo Skipped - "%OUT%" already exists. Delete or rename it first.
  goto shift
)

ffmpeg -hide_banner -probesize 200M -analyzeduration 200M ^
  -fflags +genpts+discardcorrupt -err_detect ignore_err ^
  -f mpeg -i "%SRC%" ^
  -map 0:v:0 -map 0:a:0? ^
  -vf yadif -c:v libx264 -preset medium -crf 20 -pix_fmt yuv420p ^
  -c:a aac -b:a 192k -ac 2 ^
  -movflags +faststart "%OUT%"

if errorlevel 1 (
  echo ffmpeg reported an error for this image - see the messages above.
) else (
  where ffprobe >nul 2>&1 && (
    for /f "delims=" %%D in ('ffprobe -v error -show_entries format^=duration -sexagesimal -of default^=nw^=1:nk^=1 "%OUT%"') do echo Length: %%D
  )
)

:shift
shift
goto next

:finished
echo.
echo All done.
pause
