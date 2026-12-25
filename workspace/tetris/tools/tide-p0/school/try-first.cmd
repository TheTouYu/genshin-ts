@echo off
setlocal
title QXQY - First two lessons
cd /d "%~dp0..\..\.." || exit /b 1
node "%~dp0run.mjs" --study --open
if errorlevel 1 pause
