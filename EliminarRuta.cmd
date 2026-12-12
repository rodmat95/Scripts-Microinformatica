@echo off
set /p carpeta=Ruta de la carpeta: 

:: Tomar propiedad (recursivo)
takeown /f "%carpeta%" /r /d s

:: Otorgar permisos totales al usuario actual (recomendado antes de rmdir)
icacls "%carpeta%" /grant %username%:F /t /q

:: Borrar la carpeta y su contenido
rmdir /s /q "%carpeta%"

echo Proceso finalizado.
pause