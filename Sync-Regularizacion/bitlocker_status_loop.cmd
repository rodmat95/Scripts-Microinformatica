@echo off

:loop
cls
echo Consultando estado de BitLocker
echo Ejecutando manage-bde -status...

manage-bde -status

echo.
::ping -n 5 127.0.0.1 >nul
timeout /t 5 /nobreak > nul

goto loop