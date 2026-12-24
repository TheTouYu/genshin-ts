@echo off
setlocal
title Tetris Adventure - QXQY
cd /d "%~dp0..\..\.." || exit /b 1
node "%~dp0run.mjs" --open
if errorlevel 1 pause
