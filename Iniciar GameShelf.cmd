@echo off
rem Inicia GameShelf sin ventana (la primera vez crea el acceso "GameShelf" en el menu Inicio)
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\System32\conhost.exe" (
  start "" "%SystemRoot%\System32\conhost.exe" --headless "%PS%" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0GameShelf.ps1"
) else (
  start "" "%PS%" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0GameShelf.ps1"
)
exit
