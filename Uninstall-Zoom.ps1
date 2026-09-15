# Script de Desinstalación Completa de Zoom (Global y Usuario)

Write-Host "Iniciando limpieza profunda de Zoom..." -ForegroundColor Cyan

# 1. Buscar entradas en el registro (64-bit y 32-bit)
$regPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
)

$zoomApps = Get-ItemProperty $regPaths | Where-Object { $_.DisplayName -like "*Zoom*" }

foreach ($app in $zoomApps) {
    Write-Host "Encontrado: $($app.DisplayName) ($($app.DisplayVersion))" -ForegroundColor Yellow
    
    # Intentar desinstalación limpia vía MSI si existe GUID
    if ($app.UninstallString -match '{.*}') {
        $guid = $matches[0]
        Write-Host "Ejecutando desinstalador MSI para $guid..."
        Start-Process "msiexec.exe" -ArgumentList "/x $guid /qn /norestart" -Wait
    }
    
    # Forzar eliminación de la entrada del registro para que no aparezca más
    if (Test-Path $app.PSPath) {
        Write-Host "Eliminando residuo de registro en $($app.PSPath)..."
        Remove-Item -Path $app.PSPath -Force -Recurse -ErrorAction SilentlyContinue
    }
}

# 2. Limpieza forzosa de directorios de instalación y datos
$pathsToClean = @(
    "$env:ProgramFiles\Zoom",
    "$env:ProgramFiles(x86)\Zoom",
    "$env:AppData\Zoom",
    "$env:LocalAppData\Zoom",
    "$env:ProgramData\Zoom",
    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Zoom"
)

foreach ($path in $pathsToClean) {
    if (Test-Path $path) {
        Write-Host "Borrando carpeta: $path" -ForegroundColor Gray
        Remove-Item -Path $path -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# 3. Verificación final
$finalCheck = Get-ItemProperty $regPaths | Where-Object { $_.DisplayName -like "*Zoom*" }
if (-not $finalCheck) {
    Write-Host "`nZoom ha sido eliminado por completo del sistema." -ForegroundColor Green
} else {
    Write-Host "`nAtención: Aún quedan rastros en el registro." -ForegroundColor Red
}