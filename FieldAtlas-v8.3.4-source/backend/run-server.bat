@echo off
setlocal EnableExtensions
cd /d "%~dp0"
set "PYTHON="
where py >nul 2>nul
if not errorlevel 1 set "PYTHON=py -3"
if not defined PYTHON set "PYTHON=python"
if not exist "standalone_server.py" (
  echo ERROR: standalone_server.py is missing.
  pause
  exit /b 1
)
%PYTHON% standalone_server.py
if errorlevel 1 (
  echo.
  echo Backend stopped with an error.
  pause
)
