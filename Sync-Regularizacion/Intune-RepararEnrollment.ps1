# ==============================================================================
# REPARACIÓN DE ENROLLMENT DE MICROSOFT INTUNE / SCCM
# ==============================================================================

Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "      HERRAMIENTA DE REPARACIÓN DE ENROLLMENT (INTUNE / SCCM)        " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host ""

$regBasePath = "HKLM:\SOFTWARE\Microsoft\Enrollments"
$regValueName = "MmpcEnrollmentFlag"
$taskBasePath = "\Microsoft\Windows\EnterpriseMgmt"

# * ==============================================================================
# * FUNCIÓN: Restablecimiento de la Bandera de Enrollment (MmpcEnrollmentFlag)
# * ==============================================================================
function Reset-EnrollmentFlag {
    Write-Host "[*] Consultando propiedad de registro: $regValueName..." -ForegroundColor Gray
    $flagValue = Get-ItemProperty -Path $regBasePath -Name $regValueName -ErrorAction SilentlyContinue

    if ($flagValue.$regValueName -eq 2) {
        Write-Host "  [!] Se detectó '$regValueName' con valor 2 (Bloqueo activo)." -ForegroundColor Yellow
        Write-Host "  [+] Restableciendo valor a 0..." -ForegroundColor Cyan
        Set-ItemProperty -Path $regBasePath -Name $regValueName -Value 0
        Start-Sleep -Seconds 2

        Write-Host "  [*] Reiniciando servicio 'CcmExec'..." -ForegroundColor Gray
        Restart-Service -Name "CcmExec" -Force -ErrorAction SilentlyContinue
        Write-Host "  [+] Servicio 'CcmExec' reiniciado exitosamente." -ForegroundColor Green
        return $true
    }
    else {
        $valActual = if ($null -ne $flagValue.$regValueName) { $flagValue.$regValueName } else { "No existe / Nulo" }
        Write-Host "  [*] Valor actual de '$regValueName': $valActual (No requiere reinicio preventivo)." -ForegroundColor DarkGray
        return $false
    }
}

# * Comprobación inicial de la bandera
if (Reset-EnrollmentFlag) {
    Write-Host ""
    Write-Host "[OK] Reparación de Enrollment finalizada mediante restablecimiento de bandera." -ForegroundColor Green
    Write-Host "======================================================================`n" -ForegroundColor Cyan
    exit 0
}

# * ==============================================================================
# * GESTIÓN DE TAREAS PROGRAMADAS Y PURGA DE GUIDS DE ENROLLMENT
# * ==============================================================================
Write-Host ""
Write-Host "[*] Conectando con Programador de Tareas para inspeccionar: $taskBasePath..." -ForegroundColor Gray
$taskScheduler = New-Object -ComObject Schedule.Service
$taskScheduler.Connect()

try {
    $rootFolder = $taskScheduler.GetFolder($taskBasePath)
}
catch {
    $rootFolder = $null
}

if (!$rootFolder) {
    Write-Host "  [!] No se encontró la ruta de tareas '$taskBasePath'. Nada pendiente por purgar." -ForegroundColor Yellow
    Write-Host "`n[OK] Proceso finalizado sin tareas residuales." -ForegroundColor Green
    Write-Host "======================================================================`n" -ForegroundColor Cyan
    exit 0
}

# * Filtrar subcarpetas que correspondan a GUIDs válidos
$guids = $rootFolder.GetFolders(0) | Where-Object { 
    $_.Name -match '^[{]?[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}[}]?$' 
} | ForEach-Object { $_.Name }

if (!$guids) {
    Write-Host "  [*] No se detectaron GUIDs de inscripción registrados en tareas programadas." -ForegroundColor DarkGray
    Write-Host "`n[OK] Proceso finalizado. El entorno se encuentra limpio." -ForegroundColor Green
    Write-Host "======================================================================`n" -ForegroundColor Cyan
    exit 0
}

Write-Host "  [+] Se detectaron $($guids.Count) GUID(s) de inscripción para purgar:`n" -ForegroundColor Yellow

# * Eliminación por cada GUID detectado
foreach ($guid in $guids) {
    Write-Host "  --> Procesando GUID: $guid" -ForegroundColor Cyan
    $regPath = "$regBasePath\$guid"

    if (Test-Path $regPath) {
        Write-Host "      - Eliminando clave de registro: $regPath" -ForegroundColor Gray
        Remove-Item -Path $regPath -Recurse -Force -ErrorAction SilentlyContinue
    }
    else {
        Write-Host "      - Clave de registro no presente en: $regPath" -ForegroundColor DarkGray
    }

    Write-Host "      - Eliminando tareas programadas asociadas..." -ForegroundColor Gray
    Unregister-ScheduledTask -TaskPath "$taskBasePath\$guid\*" -Confirm:$false -ErrorAction SilentlyContinue
    schtasks /delete /tn "$taskBasePath\$guid\" /f 2>&1 | Out-Null
    Write-Host "      [+] GUID depurado correctamente." -ForegroundColor Green
}

# * ==============================================================================
# * REINICIO FINAL DE SERVICIO Y RESTABLECIMIENTO DE BANDERA
# * ==============================================================================
Write-Host ""
Write-Host "[*] Reiniciando servicio 'CcmExec' tras depuración..." -ForegroundColor Gray
Restart-Service -Name "CcmExec" -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 5

Write-Host "[*] Ejecutando validación final de bandera de Enrollment..." -ForegroundColor Gray
Reset-EnrollmentFlag | Out-Null

Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "[OK] Proceso de reparación y depuración de Enrollment completado." -ForegroundColor Green
Write-Host "======================================================================`n" -ForegroundColor Cyan

exit 0