@echo off
rem Inicia GameShelf sin ventana de consola (la primera vez crea el acceso "GameShelf" en el menu Inicio)
start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0GameShelf.ps1"
