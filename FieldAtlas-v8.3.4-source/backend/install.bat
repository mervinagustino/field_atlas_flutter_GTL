@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0"
title FieldAtlas Backend Installer v8.5.2
color 0A

echo ============================================================
echo     FieldAtlas Backend v8.5.2 - No-Install Mode
echo ============================================================
echo.

echo [1/3] Checking Python 3...
set "PYTHON="
where py >nul 2>nul
if not errorlevel 1 set "PYTHON=py -3"
if not defined PYTHON (
  where python >nul 2>nul
  if not errorlevel 1 set "PYTHON=python"
)
if not defined PYTHON goto :no_python

%PYTHON% --version
if errorlevel 1 goto :no_python

echo [2/3] Checking the standard-library backend...
if not exist "standalone_server.py" goto :missing
%PYTHON% -c "import http.server, sqlite3, hashlib, json; print('Python standard-library modules are ready.')"
if errorlevel 1 goto :fail

if not exist "data" mkdir "data"
if not exist "data" goto :fail

echo [3/3] Initializing the local database...
%PYTHON% -c "import standalone_server; standalone_server.init_db(); print('SQLite database is ready.')"
if errorlevel 1 goto :fail

echo.
echo ============================================================
echo INSTALLATION SUCCESSFUL - NO EXTRA APPLICATIONS REQUIRED
echo ============================================================
echo Python detected: %PYTHON%
echo Database folder: %CD%\data
echo This mode does not install pip packages, Rust, or Visual Studio.
echo.
choice /C YN /N /M "Start FieldAtlas Backend now? [Y/N]: "
if errorlevel 2 goto :done
call start.bat
goto :done

:no_python
echo.
echo ERROR: Python 3 was not found.
echo Install Python 3.11 or newer from https://www.python.org/downloads/windows/
echo Enable "Add python.exe to PATH" during setup.
goto :pause_fail

:missing
echo ERROR: standalone_server.py is missing from this backend folder.
goto :pause_fail

:fail
echo.
echo ============================================================
echo INSTALLATION FAILED
echo ============================================================
echo Check the error above and run install.bat again.
goto :pause_fail

:done
echo.
echo Installation is complete. Run start.bat any time to start the service.
pause
exit /b 0

:pause_fail
pause
exit /b 1
