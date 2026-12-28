@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0"
title FieldAtlas Backend v8.5.2

if not exist "standalone_server.py" (
  echo ERROR: standalone_server.py is missing.
  echo Extract the complete FieldAtlas package again.
  pause
  exit /b 1
)

set "PYTHON="
where py >nul 2>nul
if not errorlevel 1 set "PYTHON=py -3"
if not defined PYTHON (
  where python >nul 2>nul
  if not errorlevel 1 set "PYTHON=python"
)
if not defined PYTHON (
  echo ERROR: Python 3 was not found.
  pause
  exit /b 1
)

set "LAN_IP="
for /f "usebackq delims=" %%A in (`powershell -NoProfile -Command "Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue ^| Where-Object {$_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' -and $_.PrefixOrigin -ne 'WellKnown'} ^| Select-Object -First 1 -ExpandProperty IPAddress"`) do set "LAN_IP=%%A"
if not defined LAN_IP set "LAN_IP=YOUR-COMPUTER-LAN-IP"

echo ============================================================
echo        Starting FieldAtlas Backend v8.5.2
echo ============================================================
echo Local dashboard: http://127.0.0.1:8000/
echo Local API docs:  http://127.0.0.1:8000/docs
echo LAN dashboard:   http://%LAN_IP%:8000/
echo LAN API docs:    http://%LAN_IP%:8000/docs
echo.
echo No Rust, Visual Studio, pip, or virtual environment is required.
echo Waiting for health check...

start "FieldAtlas Backend Server" cmd /k call "%~dp0run-server.bat"
set "HEALTH_OK=0"
for /L %%N in (1,1,20) do (
  timeout /t 1 /nobreak >nul
  %PYTHON% -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=2).read()" >nul 2>nul
  if not errorlevel 1 (
    set "HEALTH_OK=1"
    goto :healthy
  )
)

:healthy
if "%HEALTH_OK%"=="1" (
  echo.
  echo SUCCESS: FieldAtlas Backend v8.5.2 is online.
  echo This computer: http://127.0.0.1:8000/
  echo Same Wi-Fi/LAN: http://%LAN_IP%:8000/
  start "" "http://127.0.0.1:8000/"
) else (
  echo.
  echo ERROR: Health check failed after 20 seconds.
  echo Check the FieldAtlas Backend Server window for details.
  echo If Windows Firewall asks, allow Python on Private networks.
  pause
  exit /b 1
)
echo.
pause
exit /b 0
