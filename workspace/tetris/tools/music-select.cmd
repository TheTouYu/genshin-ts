@echo off
node "%~dp0music-select.mjs" --open
if errorlevel 1 pause
