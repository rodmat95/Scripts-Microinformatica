# 1. Detener procesos y servicios de Edge
Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force
Get-Service *edgeupdate* -ErrorAction SilentlyContinue | Stop-Service -Force

# 2. Borrar archivos en Program Files (x86)\Microsoft EXCEPTO EdgeWebView
$microsoftPath = "C:\Program Files (x86)\Microsoft"
if (Test-Path $microsoftPath) {
    Get-ChildItem -Path $microsoftPath -Directory | 
    Where-Object { $_.Name -match "Edge" -and $_.Name -notmatch "EdgeWebView" } | 
    ForEach-Object { 
        Write-Host "Borrando carpeta: $($_.FullName)" -ForegroundColor Yellow
        Remove-Item -Path $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Host "Validando si quedan residuos..." -ForegroundColor Cyan
$residuos = Get-ChildItem "C:\Program Files (x86)\Microsoft" -Directory -ErrorAction SilentlyContinue | 
            Where-Object { $_.Name -match "Edge" -and $_.Name -notmatch "EdgeWebView" }

if ($residuos) {
    foreach ($carpeta in $residuos) {
        Write-Host "Forzando eliminación de residuo: $($carpeta.FullName)" -ForegroundColor Red
        # Usamos rd /s /q para máxima agresividad contra archivos bloqueados
        cmd.exe /c "rd /s /q `"$($carpeta.FullName)`"" 
    }
} else {
    Write-Host "No quedan carpetas residuales de Edge." -ForegroundColor Green
}

# 3. Eliminar llaves de registro en WOW6432Node (Cualquier variante de Edge)
$uninstallPath = "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"

Get-ItemProperty $uninstallPath -ErrorAction SilentlyContinue | 
Where-Object { 
    # Captura "Edge", "Edge Update", "Microsoft Edge", etc.
    ($_.DisplayName -like "*Edge*" -or $_.PSChildName -like "*Edge*") -and 
    ($_.DisplayName -notlike "*WebView2*" -and $_.PSChildName -notlike "*WebView2*") 
} | ForEach-Object { 
    Write-Host "Eliminando llave de registro: $($_.PSPath)" -ForegroundColor Cyan
    Remove-Item -Path $_.PSPath -Recurse -Force -ErrorAction SilentlyContinue 
}

Write-Host "Limpieza de Microsoft Edge finalizada." -ForegroundColor Green

# 4. Ejecutar el instalador MSI desde la raíz de D:
$msiPath = "D:\MicrosoftEdgeEnterpriseX64.msi"

if (Test-Path $msiPath) {
    Write-Host "Instalando la versión actualizada desde $msiPath..." -ForegroundColor Cyan
    
    # /i = Instalar
    # /qn = Interfaz silenciosa (sin ventanas)
    # /norestart = No reiniciar el equipo automáticamente
    $logPath = "$env:USERPROFILE\Desktop\Edge_Install_Log.txt"
    
    Start-Process msiexec.exe -ArgumentList "/i `"$msiPath`" /qn /norestart" -Wait
    
    Write-Host "Instalación finalizada." -ForegroundColor Green
} else {
    Write-Host "Error: No se encontró el instalador en $msiPath" -ForegroundColor Red
}

# 5. Reactivar y arrancar servicios de actualización
Write-Host "Reactivando servicios de actualización..." -ForegroundColor Cyan
$edgeServices = Get-Service *edgeupdate* -ErrorAction SilentlyContinue

foreach ($service in $edgeServices) {
    Set-Service -Name $service.Name -StartupType Automatic
    Start-Service -Name $service.Name -ErrorAction SilentlyContinue
    Write-Host "Servicio $($service.Name) iniciado." -ForegroundColor Gray
}