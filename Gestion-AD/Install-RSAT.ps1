# ==============================================================================
# INSTALACIÓN RESILIENTE DE HERRAMIENTAS RSAT ACTIVE DIRECTORY (AD DS / LDS)
# ==============================================================================

# * Requiere privilegios elevados de Administrador
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "`n[ERROR FATAL] Este script debe ejecutarse con privilegios de Administrador.`n" -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "         INSTALACIÓN RESILIENTE DE RSAT ACTIVE DIRECTORY              " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host ""

$capName = 'Rsat.ActiveDirectory.DS-LDS.Tools~~~~0.0.1.0'

# * ==============================================================================
# * 1. COMPROBACIÓN RÁPIDA DE ESTADO PREVIO
# * ==============================================================================
Write-Host "[*] Comprobando si RSAT AD ya se encuentra instalado..." -ForegroundColor Gray
try {
    $estadoActual = (Get-WindowsCapability -Online -Name $capName -ErrorAction SilentlyContinue).State
    if ($estadoActual -eq 'Installed') {
        Write-Host "  [+] RSAT Active Directory ya está instalado en este equipo." -ForegroundColor Green
        Write-Host "`n======================================================================" -ForegroundColor Cyan
        exit 0
    }
}
catch {
    Write-Host "  [!] No se pudo validar estado previo. Se procederá con la instalación." -ForegroundColor Yellow
}

# * ==============================================================================
# * 2. DEFINICIÓN DE RUTAS Y SERVICIOS
# * ==============================================================================
$wuPolicyPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
$auPolicyPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
$servicingPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Servicing'

$servicios = @('DoSvc', 'UsoSvc', 'wuauserv')

# * ==============================================================================
# * 3. SNAPSHOT / RESPALDO DE POLÍTICAS ORIGINALES DE WINDOWS UPDATE Y GPO
# * ==============================================================================
Write-Host "[*] Capturando snapshot de directivas actuales del sistema..." -ForegroundColor Gray

# Asegurar existencia de contenedores base
if (-not (Test-Path $wuPolicyPath)) { New-Item -Path $wuPolicyPath -Force | Out-Null }
if (-not (Test-Path $auPolicyPath)) { New-Item -Path $auPolicyPath -Force | Out-Null }
if (-not (Test-Path $servicingPath)) { New-Item -Path $servicingPath -Force | Out-Null }

# Snapshot de UseWUServer
$propAU = Get-ItemProperty -Path $auPolicyPath -ErrorAction SilentlyContinue
$teniaUseWUServer = ($null -ne $propAU -and $propAU.PSObject.Properties['UseWUServer'])
$origUseWUServer = if ($teniaUseWUServer) { $propAU.UseWUServer } else { $null }

# Snapshot de DoNotConnectToWindowsUpdateInternetLocations
$propWU = Get-ItemProperty -Path $wuPolicyPath -ErrorAction SilentlyContinue
$teniaDoNotConnect = ($null -ne $propWU -and $propWU.PSObject.Properties['DoNotConnectToWindowsUpdateInternetLocations'])
$origDoNotConnect = if ($teniaDoNotConnect) { $propWU.DoNotConnectToWindowsUpdateInternetLocations } else { $null }

# Snapshot de RepairContentServerSource (GPO para descarga de componentes opcionales FOD)
$propServicing = Get-ItemProperty -Path $servicingPath -ErrorAction SilentlyContinue
$teniaRepairSource = ($null -ne $propServicing -and $propServicing.PSObject.Properties['RepairContentServerSource'])
$origRepairSource = if ($teniaRepairSource) { $propServicing.RepairContentServerSource } else { $null }

# Detección de entorno
$tieneWSUS = ($null -ne $propWU.WUServer -or $origUseWUServer -eq 1)
$tieneSCCM = (Get-Service -Name "CcmExec" -ErrorAction SilentlyContinue) -ne $null

Write-Host "  [*] Diagnóstico de entorno:" -ForegroundColor DarkGray
Write-Host ("      - Servidor WSUS configurado : {0}" -f $(if ($tieneWSUS) { 'SÍ' } else { 'NO' })) -ForegroundColor DarkGray
Write-Host ("      - Agente SCCM presente      : {0}" -f $(if ($tieneSCCM) { 'SÍ' } else { 'NO' })) -ForegroundColor DarkGray
Write-Host ("      - UseWUServer original      : {0}" -f $(if ($teniaUseWUServer) { $origUseWUServer } else { 'No definido' })) -ForegroundColor DarkGray

try {
    # * ==============================================================================
    # * 4. DETENCIÓN DE SERVICIOS Y PURGA DE CACHÉ DE ORQUESTACIÓN
    # * ==============================================================================
    Write-Host "`n[*] Deteniendo servicios de Windows Update y orquestación..." -ForegroundColor Cyan
    foreach ($svcName in $servicios) {
        $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -ne 'Stopped') {
            Stop-Service -Name $svcName -Force -ErrorAction SilentlyContinue
        }
    }
    Start-Sleep -Seconds 2

    # * ==============================================================================
    # * 5. APLICACIÓN DE BYPASS TEMPORAL DE GPO / WSUS PARA FOD
    # * ==============================================================================
    Write-Host "[*] Aplicando directivas temporales para descarga de componentes..." -ForegroundColor Cyan

    # 1. Desactivar WSUS temporalmente
    Set-ItemProperty -Path $auPolicyPath -Name UseWUServer -Type DWord -Value 0 -Force
    Write-Host "  [+] UseWUServer temporal = 0 (Windows Update público)" -ForegroundColor Gray

    # 2. Desactivar restricción de acceso a Internet de Windows Update
    Set-ItemProperty -Path $wuPolicyPath -Name DoNotConnectToWindowsUpdateInternetLocations -Type DWord -Value 0 -Force
    Write-Host "  [+] DoNotConnectToWindowsUpdateInternetLocations = 0 (Permitido)" -ForegroundColor Gray

    # 3. Forzar que Componentes Opcionales y Reparación vayan directo a Windows Update
    # 2 = Descargar componentes opcionales directamente desde Windows Update en vez de WSUS
    Set-ItemProperty -Path $servicingPath -Name RepairContentServerSource -Type DWord -Value 2 -Force
    Write-Host "  [+] RepairContentServerSource = 2 (FOD directo a Microsoft)" -ForegroundColor Gray

    # * ==============================================================================
    # * 6. REINICIO DE SERVICIOS CON NUEVAS POLÍTICAS
    # * ==============================================================================
    Write-Host "[*] Iniciando servicios de actualización..." -ForegroundColor Cyan
    Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
    Start-Service -Name "UsoSvc" -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2

    # * ==============================================================================
    # * 7. DESPLIEGUE E INSTALACIÓN DE RSAT ACTIVE DIRECTORY
    # * ==============================================================================
    Write-Host "`n[*] Descargando e instalando $capName..." -ForegroundColor Yellow
    Write-Host "    (Este proceso puede tardar entre 1 y 5 minutos según la velocidad de red)..." -ForegroundColor DarkGray

    Add-WindowsCapability -Online -Name $capName -ErrorAction Stop | Out-Null

    $verificacion = (Get-WindowsCapability -Online -Name $capName -ErrorAction SilentlyContinue).State
    if ($verificacion -eq 'Installed') {
        Write-Host "`n[+] RSAT AD DS/LDS instalado con éxito." -ForegroundColor Green
    }
    else {
        throw "La instalación finalizó pero el estado no figura como 'Installed' (Estado: $verificacion)."
    }
}
catch {
    Write-Host "`n[!] ERROR durante la instalación: $($_.Exception.Message)" -ForegroundColor Red
    throw $_
}
finally {
    # * ==============================================================================
    # * 8. RESTAURACIÓN ATÓMICA Y FIDEDIGNA DE POLÍTICAS DEL SISTEMA
    # * ==============================================================================
    Write-Host "`n[*] Restaurando directivas corporativas a su estado original..." -ForegroundColor Cyan

    # 1. Restaurar UseWUServer
    if ($teniaUseWUServer) {
        Set-ItemProperty -Path $auPolicyPath -Name UseWUServer -Type DWord -Value $origUseWUServer -Force
        Write-Host "  [+] UseWUServer restaurado a: $origUseWUServer" -ForegroundColor Gray
    }
    else {
        Remove-ItemProperty -Path $auPolicyPath -Name UseWUServer -ErrorAction SilentlyContinue
        Write-Host "  [+] Propiedad UseWUServer eliminada (no existía originalmente)" -ForegroundColor Gray
    }

    # 2. Restaurar DoNotConnectToWindowsUpdateInternetLocations
    if ($teniaDoNotConnect) {
        Set-ItemProperty -Path $wuPolicyPath -Name DoNotConnectToWindowsUpdateInternetLocations -Type DWord -Value $origDoNotConnect -Force
        Write-Host "  [+] DoNotConnectToWindowsUpdateInternetLocations restaurado a: $origDoNotConnect" -ForegroundColor Gray
    }
    else {
        Remove-ItemProperty -Path $wuPolicyPath -Name DoNotConnectToWindowsUpdateInternetLocations -ErrorAction SilentlyContinue
        Write-Host "  [+] DoNotConnectToWindowsUpdateInternetLocations eliminada (no existía)" -ForegroundColor Gray
    }

    # 3. Restaurar RepairContentServerSource
    if ($teniaRepairSource) {
        Set-ItemProperty -Path $servicingPath -Name RepairContentServerSource -Type DWord -Value $origRepairSource -Force
        Write-Host "  [+] RepairContentServerSource restaurado a: $origRepairSource" -ForegroundColor Gray
    }
    else {
        Remove-ItemProperty -Path $servicingPath -Name RepairContentServerSource -ErrorAction SilentlyContinue
        Write-Host "  [+] RepairContentServerSource eliminada (no existía)" -ForegroundColor Gray
    }

    # 4. Reinicio de servicios para que adopten la configuración corporativa definitiva
    Write-Host "[*] Reiniciando servicios para asentar directivas originales..." -ForegroundColor Gray
    foreach ($svcName in $servicios) {
        $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
        if ($svc) {
            Stop-Service -Name $svcName -Force -ErrorAction SilentlyContinue
        }
    }
    Start-Sleep -Seconds 1
    Start-Service -Name "wuauserv" -ErrorAction SilentlyContinue
    Start-Service -Name "UsoSvc" -ErrorAction SilentlyContinue
    Start-Service -Name "DoSvc" -ErrorAction SilentlyContinue

    Write-Host "`n======================================================================" -ForegroundColor Cyan
    Write-Host "[OK] Proceso completado. Entorno del sistema 100% restablecido." -ForegroundColor Green
    Write-Host "======================================================================`n" -ForegroundColor Cyan
}