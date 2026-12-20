@echo off
rem ===============================================================
rem  Iniciar-Indicador.cmd
rem
rem  Muestra en la bandeja el estado del DNIe (verde = puesto).
rem  Se abre en una ventana MINIMIZADA, no oculta: para pararlo
rem  basta con cerrar esa ventana. No deja nada escondido.
rem ===============================================================
start "Indicador DNIe" /min powershell -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Estado-DNIe.ps1"
