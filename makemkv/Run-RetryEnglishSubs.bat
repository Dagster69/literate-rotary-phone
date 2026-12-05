@echo off
rem Retries the films MakeMKV found but could not save (Star Wars set and others), keeping ENGLISH subtitles.
rem Close MakeMKV and Excel first. Good results are copied to the NAS; the originals are never changed.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& '%~dp0Retry-WithMakeMKV.ps1' -EnglishSubtitles -Only 'SOURCE_CODE','WALKING_TALL','TOMORROWLAND','BESTEXOTICMARIGOLDHOTEL','Without a Paddle','EAT_PRAY_LOVE','LINCOLN','THE_SKELETON_KEY','THE_SOUND_OF_MUSIC_DISC_1','ROGUE_ONE','STAR WARS 4','STAR WARS 5','RETURN_OF_THE_JEDI','Phantom menace','SUPER_8','THE_FORCE_AWAKENS','THE_LAST_JEDI','THE_PREDATOR'"
echo.
pause
