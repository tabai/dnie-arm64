@echo off
rem Lanzador de Detener.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Detener.ps1" %*
pause
