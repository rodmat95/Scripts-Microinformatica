@echo off

:: @@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
:: Batchero para limpiar  de equipos 
:: @@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
:: Version  : 1.0


echo.
echo %computername%
echo %computername%
echo .

:: ##############################################################################################
:: Configura la cantidad de procesadores en el MSConfig.
:: ##############################################################################################
bcdedit /set numproc %NUMBER_OF_PROCESSORS%

echo.
echo %computername%
echo %computername%
echo .


:: ##############################################################################################
:: Optimizando registro de Windows
:: ##############################################################################################
echo "Optimizando registro de Windows"

reg optimize


:: ##############################################################################################
:: Vaciando Papelera de reciclaje: Para todos los usuarios
:: ##############################################################################################
echo "Vaciando Papelera de reciclaje"

echo S | rd /s c:\$Recycle.bin


:: ##############################################################################################
:: Limpieza en: SoftwareDistribution, Prefetch, Temporales de Windows, Temporales de usuario.
:: ##############################################################################################
echo "Limpieza carpetas sistema"

net stop CcmExec
net stop bits
net stop wuauserv
net stop appidsvc
del /s /q "C:\Windows\SoftwareDistribution"
del /s /q "C:\Windows\Prefetch"
del /s /f /q "%SYSTEMROOT%\Temp\*.*"
del /s /f /q "%SYSTEMROOT%\ccmcache\*.*"
rd /s /q "C:\swsetup"

echo "Limpieza de temporales por usuarios"
FOR /D %%p IN ("%SystemDrive%\Users\*") DO DEL /S /F /Q "%%p\AppData\Local\Temp\*.*"

del C:\Windows\ccmcache\*.* /S /F /Q

net start bits
net start wuauserv
net start appidsvc
net start CcmExec

echo.
echo %computername%
echo %computername%
echo .
:: ##############################################################################################
:: Limpieza en: Caché del navegador Google Chrome.
:: ##############################################################################################

echo "Limpieza de Edge y Chrome"

taskkill /f /im chrome.exe /t
taskkill /f /im msedge.exe /t

for /f %%a in ('dir c:\users /b') do (
rd "c:\users\%%a\AppData\Local\Google\Chrome\User Data\Default\Cache" /s /q
rd "C:\Users\%%a\AppData\Local\Google\Chrome\User Data\Default\Service Worker\CacheStorage" /s /q

rd "c:\users\%%a\AppData\Local\Microsoft\Edge\User Data\Default\Cache\Cache_Data" /s /q
)

echo.
echo %computername%
echo %computername%
echo .
:: ##############################################################################################
:: Desactivando servicios:
:: ##############################################################################################
net stop DiagTrack


:: ##############################################################################################
:: Limpieza en: Disco C:\.
:: ##############################################################################################
echo "Configurando el CleanMgr"

REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Previous Installations" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Active Setup Temp Folders" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\BranchCache" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Downloaded Program Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\GameNewsFiles" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\GameStatisticsFiles" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\GameUpdateFiles" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Internet Cache Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Memory Dump Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Offline Pages Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Old ChkDsk Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Previous Installations" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Recycle Bin" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Service Pack Cleanup" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Setup Log Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\System error memory dump files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\System error minidump files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Temporary Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Temporary Setup Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Temporary Sync Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Thumbnail Cache" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Update Cleanup" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Upgrade Discarded Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\User file versions" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Windows Defender" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Windows Error Reporting Archive Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Windows Error Reporting Queue Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Windows Error Reporting System Archive Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Windows Error Reporting System Queue Files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Windows ESD installation files" /f /v StateFlags1337 /t REG_DWORD /d 2	
REG ADD "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Windows Upgrade Log Files" /f /v StateFlags1337 /t REG_DWORD /d 2	

echo.
echo %computername%
echo %computername%
echo .
DISM.exe /Online /Set-ReservedStorageState /State:Disabled
powercfg /hibernate off

echo.                              ___________________________________________________________________________
echo.
echo                                        La limpieza  a finalizado, porfavor reiniciar el equipo.                     
echo.                              ___________________________________________________________________________
echo.                              ___________________________________________________________________________
echo.
echo.

echo.
echo %computername%
echo %computername%
echo .