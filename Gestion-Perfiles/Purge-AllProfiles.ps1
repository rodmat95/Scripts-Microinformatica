# ==============================================================================
# PURGA GENERAL Y SANEAMIENTO NO INVASIVO DE TODOS LOS PERFILES
# ==============================================================================

# * ==============================================================================
# * CONFIGURACIÓN INICIAL Y ENTORNO
# * ==============================================================================
Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "     PURGA GENERAL NO INVASIVA DE TODOS LOS PERFILES DE USUARIO       " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host (" Fecha y Hora  : {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss")) -ForegroundColor Gray
Write-Host (" Equipo        : {0}" -f $env:COMPUTERNAME) -ForegroundColor Gray
Write-Host " Modo          : EJECUCIÓN DIRECTA (Depuración no invasiva)" -ForegroundColor Yellow
Write-Host "======================================================================`n" -ForegroundColor Cyan

# * Nota importante: Ruta del archivo de auditoría consolidado en el escritorio
$LogFile = "$env:USERPROFILE\Desktop\Reporte_Limpieza_General_Perfiles.txt"
"==============================================================================" | Out-File $LogFile -Encoding utf8
"REPORTE CONSOLIDADO DE PURGA GENERAL DE PERFILES - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" | Out-File $LogFile -Append -Encoding utf8
"Equipo: $env:COMPUTERNAME" | Out-File $LogFile -Append -Encoding utf8
"==============================================================================" | Out-File $LogFile -Append -Encoding utf8

# * ==============================================================================
# * FUNCIONES AUXILIARES DE MEDICIÓN
# * ==============================================================================
function Get-Size($Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    $items = Get-ChildItem -LiteralPath $Path -Recurse -File -ErrorAction SilentlyContinue
    if ($items) {
        $sum = ($items | Measure-Object -Property Length -Sum).Sum
        if ($null -ne $sum) {
            return [math]::Round($sum / 1MB, 2)
        }
    }
    return 0
}

# * ==============================================================================
# * DESCUBRIMIENTO Y FILTRADO DE PERFILES
# * ==============================================================================
# * Nota importante: Se excluyen cuentas de sistema y perfiles predeterminados
$PerfilesExcluidos = @('Public', 'Default', 'Default User', 'All Users')

$DirectoriosUsuarios = Get-ChildItem -LiteralPath "C:\Users" -Directory -Force -ErrorAction SilentlyContinue |
Where-Object { $PerfilesExcluidos -notcontains $_.Name }

if (-not $DirectoriosUsuarios -or $DirectoriosUsuarios.Count -eq 0) {
    Write-Host "[!] No se detectaron perfiles de usuario en C:\Users para procesar." -ForegroundColor Yellow
    return
}

$TotalUsuarios = $DirectoriosUsuarios.Count
Write-Host "[+] Perfiles de usuario detectados para procesar: $TotalUsuarios`n" -ForegroundColor Green

# * ==============================================================================
# * VALIDACIÓN PREVIA DE PROCESOS GLOBALES DE OFFICE
# * ==============================================================================
# ! Advertencia: OfficeFileCache solo se depura si ningún proceso de Office está activo
$procesosOfficeBloqueantes = @("WINWORD", "EXCEL", "POWERPNT", "OUTLOOK", "MSOSYNC")
$procesosActivos = Get-Process -Name $procesosOfficeBloqueantes -ErrorAction SilentlyContinue

$OfficeBloqueado = $false
$nombresProcBloqueo = ""
if ($procesosActivos) {
    $OfficeBloqueado = $true
    $nombresProcBloqueo = ($procesosActivos.ProcessName | Select-Object -Unique) -join ', '
    Write-Host "[!] ADVERTENCIA: Procesos de Office en ejecución ($nombresProcBloqueo)." -ForegroundColor DarkYellow
    Write-Host "    Por seguridad, OfficeFileCache será OMITIDA en todos los perfiles.`n" -ForegroundColor DarkYellow
    "ADVERTENCIA GLOBAL: OfficeFileCache omitida por procesos activos: $nombresProcBloqueo" | Out-File $LogFile -Append -Encoding utf8
}

$GranTotalLiberado = 0
$indiceUsuario = 0

# * ==============================================================================
# * CICLO PRINCIPAL DE PURGA INDENTADA POR PERFIL
# * ==============================================================================
foreach ($dirUser in $DirectoriosUsuarios) {
    $indiceUsuario++
    $UsuarioActual = $dirUser.Name
    $RaizUser = $dirUser.FullName
    $TotalLiberadoUsuario = 0

    $encabezadoUser = ">>> [$indiceUsuario/$TotalUsuarios] Procesando Perfil: $RaizUser"
    Write-Host $encabezadoUser -ForegroundColor Yellow
    "`n$encabezadoUser" | Out-File $LogFile -Append -Encoding utf8

    # --------------------------------------------------------------------------
    # FASE 1: Temporales de Descarga (Solo *.tmp y *.crdownload)
    # --------------------------------------------------------------------------
    # * Nota importante: No se tocan instaladores, ejecutables ni archivos de usuario
    $DownloadsFolder = "$RaizUser\Downloads"
    if (Test-Path -LiteralPath $DownloadsFolder) {
        $archivosTempDownloads = Get-ChildItem -LiteralPath $DownloadsFolder -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '\.(tmp|crdownload)$' }

        if ($archivosTempDownloads) {
            Write-Host "    --- [FASE 1] Descargas temporales (.tmp / .crdownload) ---" -ForegroundColor Cyan
            foreach ($f in $archivosTempDownloads) {
                $pesoF = [math]::Round($f.Length / 1MB, 2)
                $TotalLiberadoUsuario += $pesoF
                Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
                $lineaMsg = "      [X] Eliminado temporal: $($f.Name) ($pesoF MB)"
                Write-Host $lineaMsg -ForegroundColor Red
                $lineaMsg | Out-File $LogFile -Append -Encoding utf8
            }
        }
    }

    # --------------------------------------------------------------------------
    # FASE 2: Archivos Temporales de Aplicaciones (AppData\Local\Temp)
    # --------------------------------------------------------------------------
    $userTempPath = "$RaizUser\AppData\Local\Temp"
    if (Test-Path -LiteralPath $userTempPath) {
        $pesoTemp = Get-Size $userTempPath
        if ($pesoTemp -gt 0.1) {
            $TotalLiberadoUsuario += $pesoTemp
            Get-ChildItem -LiteralPath $userTempPath -Force -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
            Write-Host "    --- [FASE 2] AppData\Local\Temp ---" -ForegroundColor Cyan
            $msgTemp = "      [X] Limpieza completada ($pesoTemp MB liberados)"
            Write-Host $msgTemp -ForegroundColor Green
            $msgTemp | Out-File $LogFile -Append -Encoding utf8
        }
    }

    # --------------------------------------------------------------------------
    # FASE 3: Cachés de Navegadores Web (Chrome y Edge)
    # --------------------------------------------------------------------------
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

    $navHeaderImpreso = $false
    foreach ($item in $rutasNavegadores) {
        if (Test-Path -LiteralPath $item.Ruta) {
            $pesoNav = Get-Size $item.Ruta
            if ($pesoNav -gt 0.1) {
                if (-not $navHeaderImpreso) {
                    Write-Host "    --- [FASE 3] Cachés de navegadores web ---" -ForegroundColor Cyan
                    $navHeaderImpreso = $true
                }
                $TotalLiberadoUsuario += $pesoNav
                Get-ChildItem -LiteralPath $item.Ruta -Force -ErrorAction SilentlyContinue |
                Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                $msgNav = "      [X] $($item.Nombre): $pesoNav MB purgados"
                Write-Host $msgNav -ForegroundColor Green
                $msgNav | Out-File $LogFile -Append -Encoding utf8
            }
        }
    }

    # --------------------------------------------------------------------------
    # FASE 4: Microsoft Teams, CrashDumps y Auxiliares
    # --------------------------------------------------------------------------
    $rutasAuxiliares = @(
        @{ Nombre = "Microsoft Teams Cache"; Ruta = "$RaizUser\AppData\Roaming\Microsoft\Teams" },
        @{ Nombre = "CrashDumps del Usuario"; Ruta = "$RaizUser\AppData\Local\CrashDumps" },
        @{ Nombre = "Logs de Java Desktop"; Ruta = "$RaizUser\.jdesktop\userlibrary\default\logs" },
        @{ Nombre = "Caché de OneDrive"; Ruta = "$RaizUser\AppData\Local\Microsoft\OneDrive" }
    )

    $auxHeaderImpreso = $false
    foreach ($item in $rutasAuxiliares) {
        if (Test-Path -LiteralPath $item.Ruta) {
            $pesoAux = Get-Size $item.Ruta
            if ($pesoAux -gt 0.1) {
                if (-not $auxHeaderImpreso) {
                    Write-Host "    --- [FASE 4] Teams, CrashDumps y auxiliares ---" -ForegroundColor Cyan
                    $auxHeaderImpreso = $true
                }
                $TotalLiberadoUsuario += $pesoAux
                Get-ChildItem -LiteralPath $item.Ruta -Force -ErrorAction SilentlyContinue |
                Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                $msgAux = "      [X] $($item.Nombre): $pesoAux MB purgados"
                Write-Host $msgAux -ForegroundColor Green
                $msgAux | Out-File $LogFile -Append -Encoding utf8
            }
        }
    }

    # --------------------------------------------------------------------------
    # FASE 5: Caché y Telemetría de Microsoft Office (No invasivo)
    # --------------------------------------------------------------------------
    # * Nota importante: No se eliminan bases de datos .OST ni RoamCache (autocompletado de Outlook).
    # ! Advertencia: OfficeFileCache se omite si algún proceso de Office está en ejecución.
    $rutasOfficeSeguras = @(
        @{ Nombre = "Office WebServiceCache (16.0)"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\16.0\WebServiceCache" },
        @{ Nombre = "Office WebServiceCache (15.0)"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\15.0\WebServiceCache" },
        @{ Nombre = "Office OTele (Telemetría)"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\OTele" },
        @{ Nombre = "Office Logging"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\Logging" }
    )

    $offHeaderImpreso = $false
    foreach ($item in $rutasOfficeSeguras) {
        if (Test-Path -LiteralPath $item.Ruta) {
            $pesoOff = Get-Size $item.Ruta
            if ($pesoOff -gt 0.1) {
                if (-not $offHeaderImpreso) {
                    Write-Host "    --- [FASE 5] Caché y telemetría de Microsoft Office ---" -ForegroundColor Cyan
                    $offHeaderImpreso = $true
                }
                $TotalLiberadoUsuario += $pesoOff
                Get-ChildItem -LiteralPath $item.Ruta -Force -ErrorAction SilentlyContinue |
                Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                $msgOff = "      [X] $($item.Nombre): $pesoOff MB purgados"
                Write-Host $msgOff -ForegroundColor Green
                $msgOff | Out-File $LogFile -Append -Encoding utf8
            }
        }
    }

    # Depuración de OfficeFileCache si los procesos no están activos
    $rutasOfficeFileCache = @(
        @{ Nombre = "OfficeFileCache (16.0)"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\16.0\OfficeFileCache" },
        @{ Nombre = "OfficeFileCache (15.0)"; Ruta = "$RaizUser\AppData\Local\Microsoft\Office\15.0\OfficeFileCache" }
    )

    if ($OfficeBloqueado) {
        $msgBloqueoUser = "      [!] OfficeFileCache OMITIDA: Procesos activos ($nombresProcBloqueo). Protegida contra corrupción."
        Write-Host $msgBloqueoUser -ForegroundColor DarkYellow
        $msgBloqueoUser | Out-File $LogFile -Append -Encoding utf8
    }
    else {
        foreach ($item in $rutasOfficeFileCache) {
            if (Test-Path -LiteralPath $item.Ruta) {
                $pesoOFC = Get-Size $item.Ruta
                if ($pesoOFC -gt 0.1) {
                    if (-not $offHeaderImpreso) {
                        Write-Host "    --- [FASE 5] Caché y telemetría de Microsoft Office ---" -ForegroundColor Cyan
                        $offHeaderImpreso = $true
                    }
                    $TotalLiberadoUsuario += $pesoOFC
                    Get-ChildItem -LiteralPath $item.Ruta -Force -ErrorAction SilentlyContinue |
                    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
                    $msgOFC = "      [X] $($item.Nombre): $pesoOFC MB purgados"
                    Write-Host $msgOFC -ForegroundColor Green
                    $msgOFC | Out-File $LogFile -Append -Encoding utf8
                }
            }
        }
    }

    # Subtotal del usuario
    $GranTotalLiberado += $TotalLiberadoUsuario
    $subtotalMsg = "    [+] Subtotal liberado para $($UsuarioActual): $TotalLiberadoUsuario MB`n"
    Write-Host $subtotalMsg -ForegroundColor Yellow
    $subtotalMsg | Out-File $LogFile -Append -Encoding utf8
}

# * ==============================================================================
# * RESUMEN GENERAL CONSOLIDADO
# * ==============================================================================
$GranTotalGB = [math]::Round($GranTotalLiberado / 1024, 2)

$ResumenFinal = @"

======================================================================
               RESUMEN GENERAL DE LIMPIEZA CONSOLIDADA                
======================================================================
 Perfiles de usuario procesados : $TotalUsuarios
 Gran Total de Espacio Liberado : $GranTotalLiberado MB ($GranTotalGB GB)
 Archivo de Registro / Auditoría: $LogFile
======================================================================
"@

Write-Host $ResumenFinal -ForegroundColor Green
$ResumenFinal | Out-File $LogFile -Append -Encoding utf8

Write-Host "[+] Limpieza general completada con éxito.`n" -ForegroundColor Cyan