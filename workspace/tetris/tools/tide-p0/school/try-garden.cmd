@echo off
setlocal
title QXQY - Learning garden
cd /d "%~dp0..\..\.." || exit /b 1
node "%~dp0run.mjs" --garden --open
if errorlevel 1 pause
