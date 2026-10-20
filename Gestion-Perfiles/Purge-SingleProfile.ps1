# ==============================================================================
# PURGA Y SANEAMIENTO NO INVASIVO DE PERFIL DE USUARIO INDIVIDUAL
# ==============================================================================

param (
    # Switch para habilitar la eliminación real. Si se omite, opera en Modo Consulta (seguro)
    [switch]$Delete
)

Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "   PURGA NO INVASIVA DE PERFIL INDIVIDUAL (STANDAR MIBANCO)           " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host ""

# * ==============================================================================
# * 1. SELECCIÓN Y VALIDACIÓN DEL USUARIO
# * ==============================================================================
$Usuario = ""
while ([string]::IsNullOrWhiteSpace($Usuario)) {
    $Usuario = Read-Host ">>> Digita el nombre del usuario"
}

$RaizUser = "C:\Users\$Usuario"
$LogFile = "$env:USERPROFILE\Desktop\Reporte_Limpieza_$Usuario.txt"

if (-not (Test-Path -LiteralPath $RaizUser)) { 
    Write-Host "`n[ERROR FATAL] Usuario no encontrado en: $RaizUser`n" -ForegroundColor Red
    return 
}

$TotalLiberado = 0

# * ==============================================================================
# * FUNCIONES AUXILIARES DE MEDICIÓN Y PURGA CONTROLADA
# * ==============================================================================
function Get-Size($Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    $items = Get-ChildItem -LiteralPath $Path -Recurse -File -ErrorAction SilentlyContinue
    if ($items) {
        $sum = ($items | Measure-Object -Property Length -Sum).Sum
        return [math]::Round($sum / 1MB, 2)
    }
    return 0
}

# Configuración de modo operativo
$Modo = "MODO CONSULTA (Sin cambios en disco)"
$TextoResultado = "POTENCIAL A LIBERAR: "
if ($Delete) {
    $Modo = "MODO ELIMINACIÓN REAL"
    $TextoResultado = "LIBERADO REAL: "
}

"REPORTE $Modo - Usuario: $Usuario - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" | Out-File $LogFile -Encoding utf8
"==============================================================================" | Out-File $LogFile -Append -Encoding utf8

Write-Host "Usuario seleccionado : $Usuario" -ForegroundColor Yellow
Write-Host "Ruta del perfil      : $RaizUser" -ForegroundColor Gray
Write-Host "Modo operativo       : $Modo" -ForegroundColor $(if ($Delete) { 'Yellow' } else { 'Green' })
Write-Host "Reporte de auditoría : $LogFile`n" -ForegroundColor DarkGray

# * ==============================================================================
# * 2. TEMPORALES DE DESCARGA (NO INVASIVO: SOLO *.TMP Y *.CRDOWNLOAD)
# * ==============================================================================
# * Nota importante: No se eliminan ejecutables, instaladores ni documentos del usuario
Write-Host "--- [FASE 1] Temporales y descargas truncadas ---" -ForegroundColor Cyan
$DownloadsFolder = "$RaizUser\Downloads"

if (Test-Path -LiteralPath $DownloadsFolder) {
    $archivosTempDownloads = Get-ChildItem -LiteralPath $DownloadsFolder -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '\.(tmp|crdownload)$' }

    if ($archivosTempDownloads) {
        foreach ($f in $archivosTempDownloads) {
            $pesoF = [math]::Round($f.Length / 1MB, 2)
            $TotalLiberado += $pesoF

            if ($Delete) {
                Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
                $lineaMsg = "  [X] Eliminado temporal: $($f.Name) ($pesoF MB)"
                Write-Host $lineaMsg -ForegroundColor Red
            }
            else {
                $lineaMsg = "  [!] Temporal detectado: $($f.Name) ($pesoF MB)"
                Write-Host $lineaMsg -ForegroundColor Gray
            }
            $lineaMsg | Out-File $LogFile -Append -Encoding utf8
        }
    }
    else {
        Write-Host "  [*] No se detectaron descargas temporales o truncadas en Downloads." -ForegroundColor DarkGray
    }
}

# * ==============================================================================
# * 3. TEMPORALES DE SISTEMA Y APLICACIONES (AppData\Local\Temp)
# * ==============================================================================
Write-Host "`n--- [FASE 2] Archivos temporales de aplicaciones (AppData\Local\Temp) ---" -ForegroundColor Cyan
$userTempPath = "$RaizUser\AppData\Local\Temp"

if (Test-Path -LiteralPath $userTempPath) {
    $pesoTemp = Get-Size $userTempPath
    if ($pesoTemp -gt 0.1) {
        $TotalLiberado += $pesoTemp
        if ($Delete) {
            Get-ChildItem -LiteralPath $userTempPath -Force -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
            $msgTemp = "  [X] Limpieza completada: AppData\Local\Temp ($pesoTemp MB liberados)"
            Write-Host $msgTemp -ForegroundColor Green
        }
        else {
            $msgTemp = "  [!] Detectado: AppData\Local\Temp ($pesoTemp MB)"
            Write-Host $msgTemp -ForegroundColor Gray
        }
        $msgTemp | Out-File $LogFile -Append -Encoding utf8
    }
    else {
        Write-Host "  [*] AppData\Local\Temp se encuentra limpio." -ForegroundColor DarkGray
    }
}

# * ==============================================================================
# * 4. CACHÉS DE NAVEGADORES (CHROME Y EDGE - HOMOLOGADO CON MIBANCO)
# * ==============================================================================
Write-Host "`n--- [FASE 3] Cachés de navegadores web ---" -ForegroundColor Cyan

$rutasNavegadores = @(
    @{ Nombre = "Chrome Cache"; Ruta = "$RaizUser\AppData\Local\Google\Chrome\User Data\Default\Cache" },
    @{ Nombre = "Chrome Code Cache"; Ruta = "$RaizUser\AppData\Local\Google\Chrome\User Data\Default\Code Cache" },
    @{ Nombre = "Chrome GPUCache"; Ruta = "$RaizUser\AppData\Local\Google\Chrome\User Data\Default\GPUCache" },
    @{ Nombre = "Chrome ShaderCache"; Ruta = "$RaizUser\AppData\Local\Google\Chrome\User Data\Default\ShaderCache" },
    @{ Nombre = "Chrome Service Worker"; Ruta = "$RaizUser\AppData\Local\Google\Chrome\User Data\Default\Service Worker\CacheStorage" },
    @{ Nombre = "Chrome Crashpad"; Ruta = "$RaizUser\AppData\Local\Google\Chrome\User Data\Crashpad\reports" },
    @{ Nombre = "Edge Cache"; Ruta = "$RaizUser\AppData\Local\Microsoft\Edge\User Data\Default\Cache" },
    @{ Nombre = "Edge Code Cache"; Ruta = "$RaizUser\AppData\Local\Microsoft\Edge\User Data\Default\Code Cache" },
    @{ Nombre = "Edge GPUCache"; Ruta = "$RaizUser\AppData\Local\Microsoft\Edge\User Data\Default\GPUCache" },
    @{ Nombre = "Edge Site Characteristics"; Ruta = "$RaizUser\AppData\Local\Microsoft\Edge\User Data\Default\Site Characteristics Database" },
    @{ Nombre = "Edge Service Worker"; Ruta = "$RaizUser\AppData\Local\Microsoft\Edge\User Data\Default\Service Worker\CacheStorage" },
    @{ Nombre = "Edge Session Storage"; Ruta = "$RaizUser\AppData\Local\Microsoft\Edge\User Data\Default\Session Storage" }
)

foreach ($item in $rutasNavegadores) {
    if (Test-Path -LiteralPath $item.Ruta) {
        $pesoNav = Get-Size $item.Ruta
        if ($pesoNav -gt 0.1) {
            $TotalLiberado += $pesoNav
            if ($Delete) {
                Get-ChildItem -LiteralPath $item.Ruta -Force -ErrorAction SilentlyContinue |
                Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                $msgNav = "  [X] $($item.Nombre): $pesoNav MB purgados"
                Write-Host $msgNav -ForegroundColor Green
            }
            else {
                $msgNav = "  [!] $($item.Nombre): $pesoNav MB potenciales"
                Write-Host $msgNav -ForegroundColor Gray
            }
            $msgNav | Out-File $LogFile -Append -Encoding utf8
        }
    }
}

# * ==============================================================================
# * 5. CACHÉS DE MICROSOFT TEAMS, CRASHDUMPS Y LOGS DE APLICACIONES
# * ==============================================================================
Write-Host "`n--- [FASE 4] Teams, CrashDumps y registros auxiliares ---" -ForegroundColor Cyan

$rutasAuxiliares = @(
    @{ Nombre = "Microsoft Teams Cache"; Ruta = "$RaizUser\AppData\Roaming\Microsoft\Teams" },
    @{ Nombre = "CrashDumps del Usuario"; Ruta = "$RaizUser\AppData\Local\CrashDumps" },
    @{ Nombre = "Logs de Java Desktop"; Ruta = "$RaizUser\.jdesktop\userlibrary\default\logs" },
    @{ Nombre = "Caché de OneDrive"; Ruta = "$RaizUser\AppData\Local\Microsoft\OneDrive" }
)

foreach ($item in $rutasAuxiliares) {
    if (Test-Path -LiteralPath $item.Ruta) {
        $pesoAux = Get-Size $item.Ruta
        if ($pesoAux -gt 0.1) {
            $TotalLiberado += $pesoAux
            if ($Delete) {
                Get-ChildItem -LiteralPath $item.Ruta -Force -ErrorAction SilentlyContinue |
                Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                $msgAux = "  [X] $($item.Nombre): $pesoAux MB purgados"
                Write-Host $msgAux -ForegroundColor Green
            }
            else {
                $msgAux = "  [!] $($item.Nombre): $pesoAux MB potenciales"
                Write-Host $msgAux -ForegroundColor Gray
            }
            $msgAux | Out-File $LogFile -Append -Encoding utf8
        }
    }
}

# * ==============================================================================
# * 6. CACHÉ DE MICROSOFT OFFICE (SEGURO Y CONTROLADO)
# * ==============================================================================
# * Nota importante: No se eliminan bases de datos .OST ni RoamCache (autocompletado de Outlook).
# ! Advertencia: OfficeFileCache se depura únicamente si WINWORD, EXCEL, POWERPNT y OUTLOOK no están en ejecución.
Write-Host "`n--- [FASE 5] Caché y telemetría de Microsoft Office ---" -ForegroundColor Cyan

# 6.1 Cachés seguras de Office (WebServiceCache, OTele, Logging)
$rutasOfficeSeguras = @(
    @{ Nombre = "Office WebServiceCache (16.0)"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\16.0\WebServiceCache" },
    @{ Nombre = "Office WebServiceCache (15.0)"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\15.0\WebServiceCache" },
    @{ Nombre = "Office OTele (Telemetría)"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\OTele" },
    @{ Nombre = "Office Logging"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\Logging" }
)

foreach ($item in $rutasOfficeSeguras) {
    if (Test-Path -LiteralPath $item.Ruta) {
        $pesoOff = Get-Size $item.Ruta
        if ($pesoOff -gt 0.1) {
            $TotalLiberado += $pesoOff
            if ($Delete) {
                Get-ChildItem -LiteralPath $item.Ruta -Force -ErrorAction SilentlyContinue |
                Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                $msgOff = "  [X] $($item.Nombre): $pesoOff MB purgados"
                Write-Host $msgOff -ForegroundColor Green
            }
            else {
                $msgOff = "  [!] $($item.Nombre): $pesoOff MB potenciales"
                Write-Host $msgOff -ForegroundColor Gray
            }
            $msgOff | Out-File $LogFile -Append -Encoding utf8
        }
    }
}

# 6.2 OfficeFileCache (Caché central de documentos OneDrive/SharePoint)
$rutasOfficeFileCache = @(
    @{ Nombre = "OfficeFileCache (16.0)"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\16.0\OfficeFileCache" },
    @{ Nombre = "OfficeFileCache (15.0)"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\15.0\OfficeFileCache" }
)

$procesosOfficeBloqueantes = @("WINWORD", "EXCEL", "POWERPNT", "OUTLOOK", "MSOSYNC")
$procesosActivos = Get-Process -Name $procesosOfficeBloqueantes -ErrorAction SilentlyContinue

if ($procesosActivos) {
    $nombresProc = ($procesosActivos.ProcessName | Select-Object -Unique) -join ', '
    $msgBloqueo = "  [!] OfficeFileCache OMITIDA: Procesos activos en ejecución ($nombresProc). Se protege para evitar corrupción o pérdida de cambios no sincronizados."
    Write-Host $msgBloqueo -ForegroundColor DarkYellow
    $msgBloqueo | Out-File $LogFile -Append -Encoding utf8
}
else {
    foreach ($item in $rutasOfficeFileCache) {
        if (Test-Path -LiteralPath $item.Ruta) {
            $pesoOFC = Get-Size $item.Ruta
            if ($pesoOFC -gt 0.1) {
                $TotalLiberado += $pesoOFC
                if ($Delete) {
                    Get-ChildItem -LiteralPath $item.Ruta -Force -ErrorAction SilentlyContinue |
                    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                    $msgOFC = "  [X] $($item.Nombre): $pesoOFC MB purgados"
                    Write-Host $msgOFC -ForegroundColor Green
                }
                else {
                    $msgOFC = "  [!] $($item.Nombre): $pesoOFC MB potenciales"
                    Write-Host $msgOFC -ForegroundColor Gray
                }
                $msgOFC | Out-File $LogFile -Append -Encoding utf8
            }
        }
    }
}

# * ==============================================================================
# * 7. RESUMEN FINAL
# * ==============================================================================
$ResumenFinal = "`n============================ RESUMEN ============================`nTOTAL ESPACIO $TextoResultado $TotalLiberado MB"
Write-Host $ResumenFinal -ForegroundColor Green
$ResumenFinal | Out-File $LogFile -Append -Encoding utf8

Write-Host "`n[+] Reporte guardado con éxito en el Escritorio:" -ForegroundColor Cyan
Write-Host "    $LogFile" -ForegroundColor DarkGray
Write-Host "=================================================================`n" -ForegroundColor C=an==========================`n" -ForegroundColor C=an==========================`n" -ForegroundColor Cyan