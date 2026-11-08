@echo off
rem Leapfrog Labs - https://leapfrog.lerias.org - MIT licensed
rem Double-click me. Runs setup-windows.ps1 for this window only (no admin,
rem no system settings changed), then waits so you can read the result.
title Leapfrog Labs - setup
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup-windows.ps1" %*
echo.
pause
