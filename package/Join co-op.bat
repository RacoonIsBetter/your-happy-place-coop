@echo off
cd /d "%~dp0"
set /p ADDR=Host address: 
set /p NAME=Your name: 
set /p CODE=Join code: 
echo.
echo Leave this window open and start the game.
yhpcoop.exe join "%ADDR%" -name "%NAME%" -code "%CODE%"
pause
