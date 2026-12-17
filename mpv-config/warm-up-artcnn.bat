@echo off
rem One-time warm-up: compiles the ArtCNN C4F32 shaders into mpvs shader cache
rem in a small window, so low-res videos open quickly afterwards.
rem Optional: drag a low-res video onto this file to warm up with it.
echo Compiling ArtCNN C4F32 shaders. This can take 5-15 minutes.
echo The mpv window stays black until it finishes, then plays 5 seconds and closes.
echo Do not open other videos until this window says Done.
set "SRC=%~1"
if "%SRC%"=="" set "SRC=av://lavfi:testsrc2=size=426x240:rate=60"
"%ProgramFiles%\MPV Player\mpv.exe" --load-scripts=no --idle=no --player-operation-mode=cplayer --fullscreen=no --geometry=960x540 --input-ipc-server= --autocreate-playlist=no --keep-open=no --mute=yes --end=5 --force-window=immediate "%SRC%"
echo.
echo Done. Low-res videos should now open in a second or two.
pause
