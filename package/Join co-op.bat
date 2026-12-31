@echo off
cd /d "%~dp0"
rem Windows may unzip into a subfolder. Put the mod where the game looks for it.
if exist "..\VHSLiminal.exe" if exist "..\ue4ss\Mods" xcopy /e /i /y /q "ue4ss\Mods\YHPCoop" "..\ue4ss\Mods\YHPCoop" >nul
set /p ADDR=Host address: 
set /p NAME=Your name: 
set /p CODE=Join code: 
echo.
echo Leave this window open and start the game.
yhpcoop.exe join "%ADDR%" -name "%NAME%" -code "%CODE%"
pause
