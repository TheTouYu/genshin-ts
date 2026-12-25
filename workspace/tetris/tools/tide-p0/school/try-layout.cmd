@echo off
setlocal
title QXQY - Second lesson layout
cd /d "%~dp0..\..\.." || exit /b 1
node "%~dp0run.mjs" --study --layout=**w....... --open
if errorlevel 1 pause
