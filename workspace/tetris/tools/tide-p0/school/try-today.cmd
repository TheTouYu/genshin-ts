@echo off
setlocal
title QXQY - Daily puzzle
cd /d "%~dp0..\..\.." || exit /b 1
node "%~dp0run.mjs" --today --open
if errorlevel 1 pause
