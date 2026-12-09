@echo off
setlocal
rem ------------------------------------------------------------------
rem  Makes a .mov copy of one or more .mp4 files with NO re-encode.
rem  The video and audio are copied as they are, so quality is identical
rem  and it takes a minute or two per file.
rem  Use: drag one or more .mp4 files onto this file.
rem  Output: same name, .mov, in the same folder.
rem ------------------------------------------------------------------
if "%~1"=="" (echo Drag one or more .mp4 files onto this file. & pause & exit /b 1)
where ffmpeg >nul 2>&1 || (echo ffmpeg was not found. & pause & exit /b 1)
:next
if "%~1"=="" goto done
set "IN=%~f1"
set "MOV=%~dpn1.mov"
echo.
echo MP4: %IN%
echo MOV: %MOV%
if exist "%MOV%" (echo MOV already exists - skipping. & goto skip)
ffmpeg -hide_banner -i "%IN%" -c copy -movflags +faststart "%MOV%"
if errorlevel 1 (
  echo Failed - removing the incomplete MOV.
  if exist "%MOV%" del "%MOV%"
  goto skip
)
for /f "delims=" %%D in ('ffprobe -v error -show_entries format^=duration -sexagesimal -of default^=nw^=1:nk^=1 "%MOV%" 2^>nul') do echo MOV length: %%D
:skip
shift
goto next
:done
echo.
echo All done.
pause
