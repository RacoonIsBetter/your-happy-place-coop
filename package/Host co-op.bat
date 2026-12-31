@echo off
cd /d "%~dp0"
rem Windows may unzip into a subfolder. Put the mod where the game looks for it.
if exist "..\VHSLiminal.exe" if exist "..\ue4ss\Mods" xcopy /e /i /y /q "ue4ss\Mods\YHPCoop" "..\ue4ss\Mods\YHPCoop" >nul
set /p NAME=Your name: 
set /p CODE=Join code to give your friends (no spaces): 
set /p PLAYERS=Players, 2 to 4 (more than 2 is risky) [2]: 
if "%PLAYERS%"=="" set PLAYERS=2
set SHARED=
choice /m "Shared death (one death restarts the whole game)"
if %errorlevel%==1 set SHARED=-shared-death
echo.
echo Leave this window open and start the game.
yhpcoop.exe host -name "%NAME%" -code "%CODE%" -players %PLAYERS% %SHARED%
pause
