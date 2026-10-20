# ==============================================================================
# ACTUALIZACIÓN LIMPIA Y ROBUSTA DE MICROSOFT EDGE CORPORATIVO (SIN DUPLICADOS)
# ==============================================================================

[CmdletBinding()]
param (
    # Ruta del paquete instalador MSI corporativo
    [Parameter()]
    [string]$MsiPath = "D:\MicrosoftEdgeEnterpriseX64.msi"
)

# * Requiere privilegios elevados de Administrador
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "`n[ERROR FATAL] Este script debe ejecutarse con privilegios de Administrador.`n" -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "      ACTUALIZACIÓN LIMPIA DE MICROSOFT EDGE (ENTERPRISE MSI)         " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host ""

# * ==============================================================================
# * 1. VALIDACIÓN PREVIA DEL INSTALADOR MSI
# * ==============================================================================
if (-not (Test-Path -LiteralPath $MsiPath)) {
    Write-Host "[ERROR FATAL] No se encontró el instalador MSI en la ruta especificada:" -ForegroundColor Red
    Write-Host "              $MsiPath" -ForegroundColor Yellow
    Write-Host "`nPor favor verifica que el archivo exista en la unidad antes de continuar.`n" -ForegroundColor Gray
    exit 1
}

$msiFileItem = Get-Item -LiteralPath $MsiPath
Write-Host "[*] Instalador detectado: $($msiFileItem.Name) ($([math]::Round($msiFileItem.Length / 1MB, 2)) MB)" -ForegroundColor Gray

# * ==============================================================================
# * 2. DETENCIÓN DE PROCESOS ACTIVOS Y SERVICIOS EN SEGUNDO PLANO
# * ==============================================================================
Write-Host "`n[*] Cerrando procesos activos de Microsoft Edge..." -ForegroundColor Cyan

$procesosEdge = @('msedge', 'MicrosoftEdgeUpdate', 'identity_helper', 'mshost')
foreach ($proc in $procesosEdge) {
    $running = Get-Process -Name $proc -ErrorAction SilentlyContinue
    if ($running) {
        Stop-Process -Name $proc -Force -ErrorAction SilentlyContinue
        Write-Host "  [+] Proceso '$proc' finalizado." -ForegroundColor DarkGray
    }
}

Write-Host "[*] Deteniendo temporalmente servicios de actualización de Edge..." -ForegroundColor Cyan
$edgeServices = Get-Service -Name "*edgeupdate*" -ErrorAction SilentlyContinue
foreach ($svc in $edgeServices) {
    if ($svc.Status -ne 'Stopped') {
        Stop-Service -Name $svc.Name -Force -ErrorAction SilentlyContinue
        Write-Host "  [+] Servicio '$($svc.Name)' detenido." -ForegroundColor DarkGray
    }
}
Start-Sleep -Seconds 1

# * ==============================================================================
# * 3. DETECCIÓN Y PURGA DE INSTALACIONES MSI PREVIAS (PREVENCIÓN DE DUPLICADOS)
# * ==============================================================================
Write-Host "`n[*] Auditando registros de desinstalación para prevenir versiones duplicadas..." -ForegroundColor Cyan

$rutasUninstall = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
)

# ? Aclaración: Buscar GUIDs de MSI previos de Edge excluyendo explícitamente WebView2
$instalacionesPrevias = Get-ItemProperty -Path $rutasUninstall -ErrorAction SilentlyContinue |
Where-Object {
    $_.DisplayName -like "*Microsoft Edge*" -and
    $_.DisplayName -notlike "*WebView2*" -and
    $_.PSChildName -match '^[{]?[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}[}]?$'
}

if ($instalacionesPrevias) {
    foreach ($prevApp in $instalacionesPrevias) {
        $guidAnterior = $prevApp.PSChildName
        Write-Host "  [!] Se detectó registro previo de MSI: $($prevApp.DisplayName) (Versión: $($prevApp.DisplayVersion))" -ForegroundColor Yellow
        Write-Host "      GUID: $guidAnterior" -ForegroundColor DarkGray
        Write-Host "      Ejecutando desinstalación limpia del paquete anterior para evitar duplicados..." -ForegroundColor Gray

        # * Desinstalación desatendida del GUID previo
        $procUninstall = Start-Process -FilePath "msiexec.exe" -ArgumentList "/x `"$guidAnterior`" /qn /norestart" -PassThru -Wait
        if ($procUninstall.ExitCode -in @(0, 3010)) {
            Write-Host "      [+] Registro previo $guidAnterior purgado exitosamente." -ForegroundColor Green
        }
        else {
            Write-Host "      [!] Advertencia al desinstalar versión previa (Código: $($procUninstall.ExitCode)). Se continuará con la actualización." -ForegroundColor Yellow
        }
    }
}
else {
    Write-Host "  [*] No se detectaron registros MSI duplicados o conflictivos en el sistema." -ForegroundColor DarkGray
}

# * ==============================================================================
# * 4. DESPLIEGUE DEL NUEVO PAQUETE MSI CON 'ALLOWDOWNGRADE=1'
# * ==============================================================================
$logPath = Join-Path -Path $env:TEMP -ChildPath "Edge_Enterprise_Install.log"
$argsMsi = "/i `"$MsiPath`" /qn /norestart ALLOWDOWNGRADE=1 /L*v `"$logPath`""

Write-Host "`n[*] Instalando nueva versión corporativa desde paquete MSI..." -ForegroundColor Cyan
Write-Host "    Argumentos : /qn /norestart ALLOWDOWNGRADE=1" -ForegroundColor DarkGray
Write-Host "    Log Verbose: $logPath" -ForegroundColor DarkGray

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$procInstall = Start-Process -FilePath "msiexec.exe" -ArgumentList $argsMsi -PassThru -Wait
$sw.Stop()

$exitCode = $procInstall.ExitCode

# * Evaluación del resultado del instalador
switch ($exitCode) {
    0 {
        Write-Host "`n[+] Instalación completada exitosamente (Código: 0 | Tiempo: $($sw.Elapsed.ToString('mm\:ss')))." -ForegroundColor Green
    }
    3010 {
        Write-Host "`n[+] Instalación completada con éxito (Código: 3010 - Requiere reinicio diferido)." -ForegroundColor Yellow
    }
    default {
        Write-Host "`n[ERROR FATAL] Falló la instalación de Microsoft Edge (Código de salida MSI: $exitCode)." -ForegroundColor Red
        Write-Host "              Consulta los detalles técnicos en el archivo de log:" -ForegroundColor Yellow
        Write-Host "              $logPath`n" -ForegroundColor Yellow
    }
}

# * ==============================================================================
# * 5. REACTIVACIÓN Y ARRANQUE DE SERVICIOS DE ACTUALIZACIÓN
# * ==============================================================================
Write-Host "[*] Reactivando y asegurando servicios de actualización..." -ForegroundColor Cyan
$edgeServices = Get-Service -Name "*edgeupdate*" -ErrorAction SilentlyContinue
foreach ($svc in $edgeServices) {
    Set-Service -Name $svc.Name -StartupType Automatic -ErrorAction SilentlyContinue
    Start-Service -Name $svc.Name -ErrorAction SilentlyContinue
    Write-Host "  [+] Servicio '$($svc.Name)' configurado en Automático e iniciado." -ForegroundColor Gray
}

# * ==============================================================================
# * 6. VERIFICACIÓN FINAL DE LA VERSIÓN INSTALADA
# * ==============================================================================
$edgeExePath = "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
if (-not (Test-Path $edgeExePath)) {
    $edgeExePath = "C:\Program Files\Microsoft\Edge\Application\msedge.exe"
}

Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
if (Test-Path $edgeExePath) {
    $versionFinal = (Get-Item -LiteralPath $edgeExePath).VersionInfo.ProductVersion
    Write-Host "   ESTADO FINAL: Microsoft Edge actualizado correctamente             " -ForegroundColor Green
    Write-Host "   VERSIÓN     : $versionFinal                                        " -ForegroundColor Yellow
    Write-Host "   UBICACIÓN   : $edgeExePath                                         " -ForegroundColor Gray
}
else {
    Write-Host "   [!] Advertencia: No se localizó el ejecutable principal en la ruta esperada." -ForegroundColor Yellow
}
Write-Host "======================================================================`n" -ForegroundColor Cyan

exit $exitCode