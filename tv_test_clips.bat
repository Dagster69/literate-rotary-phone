@echo off
setlocal
rem ------------------------------------------------------------------
rem  Makes two 2-minute test clips for an old TV from a .vro or .ibq:
rem    <name>_test_mpeg2.mpg   (DVD-style MPEG-2, safest for old TVs)
rem    <name>_test_xvid.avi    (XviD + MP3, common on older TVs)
rem  Use: drag the .vro or .ibq file onto this file.
rem ------------------------------------------------------------------
if "%~1"=="" (echo Drag a .vro or .ibq file onto this file. & pause & exit /b 1)
where ffmpeg >nul 2>&1 || (echo ffmpeg was not found. & pause & exit /b 1)
set "SRC=%~f1"
set "A=%~dpn1_test_mpeg2.mpg"
set "B=%~dpn1_test_xvid.avi"
echo.
echo Making %A%
ffmpeg -y -hide_banner -probesize 200M -analyzeduration 200M -t 120 -f mpeg -i "%SRC%" -sn -dn -vf yadif,scale=720:576 -aspect 4:3 -c:v mpeg2video -b:v 8M -maxrate 9M -bufsize 1835k -c:a mp2 -b:a 224k "%A%"
echo.
echo Making %B%
ffmpeg -y -hide_banner -probesize 200M -analyzeduration 200M -t 120 -f mpeg -i "%SRC%" -sn -dn -vf yadif,scale=720:576 -aspect 4:3 -c:v mpeg4 -vtag xvid -q:v 3 -c:a libmp3lame -b:a 192k "%B%"
echo.
echo Done. Copy both test files to the USB stick and try them on the TV.
pause
