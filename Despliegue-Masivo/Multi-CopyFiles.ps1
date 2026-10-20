# ==============================================================================
# CONFIGURACIÓN DEL DESPLIEGUE
# ==============================================================================

<#
# Opción 1: Generación de equipos por rangos o contadores (ej. AVDs o puestos)
$computers = (19..38) + (149..163) | ForEach-Object { "A12AVD01-$_" }
#>

# Opción 2: Lista explícita de equipos o direcciones IP
$computers = @(
    'FS816'
)

# Ruta origen (puede ser un archivo o una carpeta; ruta local o recurso compartido UNC)
$sourcePath = 'D:\0. Empaquetado\Netskope\Netskope'

# Ruta destino
$shareRoot = 'C$'     # Recurso administrativo destino ('C$', 'D$', 'C', etc.)
$relativePath = 'TEMP'   # '' = raíz del recurso compartido | 'Subcarpeta' = ruta relativa

# Hilos paralelos de Robocopy para carpetas (recomendado: 8 a 16)
$robocopyThreads = 8

# Forzar siempre la copia y reemplazo (sobrescritura) aunque ya exista un archivo o carpeta igual en destino
$forceOverwrite = $true

# En copias de carpetas, eliminar en destino archivos que ya no existan en origen (/PURGE)
# $false = no elimina archivos adicionales en destino (seguro)
# $true  = elimina archivos obsoletos/huérfanos en destino
$purgeExtraFiles = $false

# ==============================================================================
# FUNCIONES AUXILIARES (COMPATIBILIDAD POWERSHELL 5.1)
# ==============================================================================

function Test-SMBPort {
    <#
    .SYNOPSIS
        Verifica rápidamente si el puerto SMB (445) responde antes de llamar a Test-Path.
        Evita bloqueos de 30-45 segundos de timeout de Windows en equipos apagados o fuera de línea.
    #>
    param (
        [string]$ComputerName,
        [int]$Port = 445,
        [int]$TimeoutMs = 1200
    )

    try {
        $tcpClient = New-Object System.Net.Sockets.TcpClient
        $asyncResult = $tcpClient.BeginConnect($ComputerName, $Port, $null, $null)
        $waitHandle = $asyncResult.AsyncWaitHandle
        if (-not $waitHandle.WaitOne($TimeoutMs, $false)) {
            $tcpClient.Close()
            return $false
        }
        $tcpClient.EndConnect($asyncResult)
        $tcpClient.Close()
        return $true
    }
    catch {
        return $false
    }
}

function Get-SafeRoboPath {
    <#
    .SYNOPSIS
        Normaliza rutas para evitar el bug de comillas escapadas (\" ) en la sintaxis de Robocopy en Windows.
    #>
    param ([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) { return $Path }
    
    # Si termina en barra y no es la raíz de una unidad (ej. "D:\Carpeta\")
    if ($Path.Length -gt 3 -and $Path.EndsWith('\')) {
        return $Path.TrimEnd('\')
    }
    # Si es raíz de unidad (ej. "D:\"), "D:\" escapa la comilla en Windows. "D:\." apunta a la raíz sin barra final
    if ($Path.Length -le 3 -and $Path.EndsWith('\')) {
        return ($Path.TrimEnd('\') + '\.')
    }
    return $Path
}

# ==============================================================================
# VALIDACIÓN PREVIA DEL ORIGEN (FAIL-FAST)
# ==============================================================================

if (-not (Test-Path -LiteralPath $sourcePath)) {
    Write-Host "`n[ERROR FATAL] La ruta origen no existe o no es accesible:" -ForegroundColor Red
    Write-Host "  -> $sourcePath`n" -ForegroundColor Yellow
    return
}

if (-not $computers -or $computers.Count -eq 0) {
    Write-Host "`n[ERROR FATAL] La lista de equipos `$computers está vacía.`n" -ForegroundColor Red
    return
}

$sourceItem = Get-Item -LiteralPath $sourcePath -ErrorAction Stop
$isDirectory = $sourceItem.PSIsContainer
$itemName = $sourceItem.Name

# Normalización del recurso administrativo y subcarpeta
$cleanShare = $shareRoot.Trim().TrimEnd(':').TrimEnd('$') + '$'
$cleanRelative = if ($relativePath) { $relativePath.Trim().Trim('\').Trim('/') } else { '' }

# Cálculo inicial del tamaño del elemento origen
$totalBytes = 0
$fileCount = 1

if ($isDirectory) {
    Write-Host "Calculando tamaño de carpeta origen..." -ForegroundColor DarkGray
    $sourceFiles = Get-ChildItem -LiteralPath $sourcePath -Recurse -File -ErrorAction SilentlyContinue
    $fileCount = ($sourceFiles | Measure-Object).Count
    $totalBytes = ($sourceFiles | Measure-Object -Property Length -Sum).Sum
    $tamanoStr = "$([math]::Round($totalBytes / 1MB, 2)) MB ($fileCount archivos)"
}
else {
    $totalBytes = $sourceItem.Length
    $tamanoStr = "$([math]::Round($totalBytes / 1MB, 2)) MB"
}

# ==============================================================================
# ENCABEZADO
# ==============================================================================

$totalEquipos = $computers.Count
$globalSw = [System.Diagnostics.Stopwatch]::StartNew()

$tipoStr = if ($isDirectory) { 'Carpeta' } else { 'Archivo' }
$destRelStr = if ($cleanRelative) { "$cleanRelative\$itemName" } else { $itemName }
$reemplazoStr = if ($forceOverwrite) { 'Forzado (Sobrescribir/Reemplazar siempre)' } else { 'Estándar' }

Write-Host ""
Write-Host "===== DESPLIEGUE MASIVO DE ARCHIVOS (ROBOCOPY) =====" -ForegroundColor Cyan
Write-Host "Elemento : $itemName [$tipoStr]" -ForegroundColor Yellow
Write-Host "Tamaño   : $tamanoStr" -ForegroundColor Gray
Write-Host "Origen   : $sourcePath" -ForegroundColor Gray
Write-Host "Destino  : \{equipo}\$cleanShare\$destRelStr" -ForegroundColor Gray
Write-Host "Reemplazo: $reemplazoStr" -ForegroundColor Gray
Write-Host "Equipos  : $totalEquipos" -ForegroundColor Gray
Write-Host ("Fecha    : {0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -ForegroundColor Gray
Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host ""

# ==============================================================================
# BUCLE DE DESPLIEGUE
# ==============================================================================

$actual = 0
$resultados = New-Object System.Collections.Generic.List[PSCustomObject]

try {
    foreach ($pc in $computers) {
        $actual++
        $pcSw = [System.Diagnostics.Stopwatch]::StartNew()
        $now = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        $tempLog = $null
        $proc = $null
        $exit = $null

        # 1. Progreso General (Equipos completados)
        $pctGeneral = [math]::Min(100, [int]((($actual - 1) / $totalEquipos) * 100))
        Write-Progress -Id 1 -Activity "Despliegue de: $itemName" `
            -Status "Equipo $actual de $totalEquipos : $pc (General: $pctGeneral%)" `
            -PercentComplete $pctGeneral

        # Construcción de rutas de destino
        $sharePath = "\\$pc\$cleanShare"
        $destRoot = if ($cleanRelative) { "$sharePath\$cleanRelative" } else { $sharePath }
        $destPath = Join-Path -Path $destRoot -ChildPath $itemName

        try {
            # 2. Comprobación rápida de puerto SMB (445)
            Write-Progress -Id 2 -ParentId 1 -Activity "Copiando a $pc" `
                -Status "Verificando conexión SMB (Puerto 445)..." `
                -PercentComplete 5

            if (-not (Test-SMBPort -ComputerName $pc)) {
                throw "SIN CONEXION: El equipo no responde en el puerto SMB 445 (posiblemente apagado o bloqueado por firewall)"
            }

            # 3. Validación de acceso al recurso administrativo
            if (-not (Test-Path -LiteralPath $sharePath)) {
                throw "ACCESO DENEGADO: No existe o no hay permisos en el recurso administrativo $sharePath"
            }

            # 4. Crear carpeta destino si no existe
            if (-not (Test-Path -LiteralPath $destRoot)) {
                New-Item -Path $destRoot -ItemType Directory -Force | Out-Null
            }

            # 4.1 Preparación de destino y resolución de conflictos de tipo
            if ($isDirectory) {
                # Si en destino existe un ARCHIVO con el mismo nombre de la carpeta, eliminarlo
                if (Test-Path -LiteralPath $destPath -PathType Leaf) {
                    Remove-Item -LiteralPath $destPath -Force -ErrorAction SilentlyContinue
                }
            }
            else {
                # Si en destino existe una CARPETA con el mismo nombre del archivo, eliminarla
                if (Test-Path -LiteralPath $destPath -PathType Container) {
                    Remove-Item -LiteralPath $destPath -Recurse -Force -ErrorAction SilentlyContinue
                }
                elseif ($forceOverwrite -and (Test-Path -LiteralPath $destPath -PathType Leaf)) {
                    # Si ya existe el archivo en destino y forzamos reemplazo, eliminarlo
                    # para garantizar una copia limpia y monitoreo real del progreso
                    Remove-Item -LiteralPath $destPath -Force -ErrorAction SilentlyContinue
                }
            }

            # 5. Ejecución de la transferencia con Robocopy
            Write-Progress -Id 2 -ParentId 1 -Activity "Copiando a $pc" `
                -Status "Transfiriendo $itemName..." `
                -PercentComplete 20

            $tempLog = [System.IO.Path]::GetTempFileName()

            if ($isDirectory) {
                # --- COPIA DE CARPETA ---
                $safeSrc = Get-SafeRoboPath $sourcePath
                $safeDst = Get-SafeRoboPath $destPath

                # Flags Robocopy:
                # /E = subdirectorios (incluso vacíos), /R:1 = 1 reintento, /W:2 = 2 seg espera, /MT:8 = multihilo
                # /IS = incluir archivos iguales, /IT = incluir archivos modificados/atributos, /IM = incluir cambios de hora
                $roboFlags = @('/E', '/R:1', '/W:2', '/NFL', '/NDL', '/NP', "/MT:$robocopyThreads")
                if ($forceOverwrite) {
                    $roboFlags += @('/IS', '/IT', '/IM')
                }
                if ($purgeExtraFiles) {
                    $roboFlags += '/PURGE'
                }

                $robocopyArgs = "`"$safeSrc`" `"$safeDst`" " + ($roboFlags -join ' ') + " /LOG:`"$tempLog`""
                
                $psi = New-Object System.Diagnostics.ProcessStartInfo
                $psi.FileName = "robocopy.exe"
                $psi.Arguments = $robocopyArgs
                $psi.UseShellExecute = $false
                $psi.CreateNoWindow = $true
                $proc = [System.Diagnostics.Process]::Start($psi)

                while (-not $proc.HasExited) {
                    Write-Progress -Id 2 -ParentId 1 -Activity "Copiando carpeta a $pc" `
                        -Status "Transfiriendo archivos ($tamanoStr) | Tiempo: $($pcSw.Elapsed.ToString('mm\:ss'))" `
                        -PercentComplete 50
                    Start-Sleep -Milliseconds 500
                }

                $proc.WaitForExit()
                $exit = $proc.ExitCode
                $proc.Close()
                $proc = $null

            }
            else {
                # --- COPIA DE ARCHIVO INDIVIDUAL ---
                $sourceDir = (Split-Path -Path $sourcePath -Parent)
                $sourceFile = (Split-Path -Path $sourcePath -Leaf)
                $safeSrcDir = Get-SafeRoboPath $sourceDir
                $safeDstDir = Get-SafeRoboPath $destRoot

                $roboFlags = @('/R:1', '/W:2', '/NFL', '/NDL', '/NP')
                if ($forceOverwrite) {
                    $roboFlags += @('/IS', '/IT', '/IM')
                }

                $robocopyArgs = "`"$safeSrcDir`" `"$safeDstDir`" `"$sourceFile`" " + ($roboFlags -join ' ') + " /LOG:`"$tempLog`""
                
                $psi = New-Object System.Diagnostics.ProcessStartInfo
                $psi.FileName = "robocopy.exe"
                $psi.Arguments = $robocopyArgs
                $psi.UseShellExecute = $false
                $psi.CreateNoWindow = $true
                $proc = [System.Diagnostics.Process]::Start($psi)

                while (-not $proc.HasExited) {
                    $currentBytes = if (Test-Path -LiteralPath $destPath) {
                        (Get-Item -LiteralPath $destPath -ErrorAction SilentlyContinue).Length
                    }
                    else { 0 }

                    if ($totalBytes -gt 0 -and $currentBytes) {
                        $subPct = [math]::Min(99, [int](($currentBytes / $totalBytes) * 100))
                        $mbCopied = [math]::Round($currentBytes / 1MB, 1)
                        $mbTotal = [math]::Round($totalBytes / 1MB, 1)
                        Write-Progress -Id 2 -ParentId 1 -Activity "Copiando archivo a $pc" `
                            -Status "Transfiriendo: $mbCopied MB de $mbTotal MB ($subPct%) | Tiempo: $($pcSw.Elapsed.ToString('mm\:ss'))" `
                            -PercentComplete $subPct
                    }
                    else {
                        Write-Progress -Id 2 -ParentId 1 -Activity "Copiando archivo a $pc" `
                            -Status "Transfiriendo... ($($pcSw.Elapsed.ToString('mm\:ss')))" `
                            -PercentComplete 20
                    }
                    Start-Sleep -Milliseconds 400
                }

                $proc.WaitForExit()
                $exit = $proc.ExitCode
                $proc.Close()
                $proc = $null
            }

            $pcSw.Stop()

            # 6. Capturar mensaje de error específico de Windows/Robocopy si ocurrió un fallo
            $robocopyErrorMsg = $null
            if (Test-Path -LiteralPath $tempLog) {
                if ($exit -eq $null -or $exit -ge 8 -or (($exit -band 4) -ne 0)) {
                    $rawErrors = Get-Content -LiteralPath $tempLog -ErrorAction SilentlyContinue | Where-Object { $_ -match 'ERROR' }
                    if ($rawErrors) {
                        # Extraer las líneas de error más relevantes limpiando espacios
                        $robocopyErrorMsg = ($rawErrors | ForEach-Object { $_.Trim() } | Select-Object -First 2) -join ' | '
                    }
                }
                Remove-Item -LiteralPath $tempLog -Force -ErrorAction SilentlyContinue
            }

            # 7. Evaluación del código de salida de Robocopy
            # Robocopy Bitmask:
            # 1: Archivos copiados OK
            # 2: Archivos adicionales (extras) en destino
            # 4: Archivos no coincidentes (mismatched)
            # 8: Errores durante la copia (reintentos agotados)
            # 16: Error grave (acceso denegado o sintaxis)
            $exists = Test-Path -LiteralPath $destPath
            $hasErrors = ($exit -eq $null) -or ($exit -ge 8) -or (($exit -band 8) -ne 0) -or (($exit -band 16) -ne 0)
            $filesCopied = ($exit -ne $null) -and ((($exit -band 1) -ne 0))
            $hasMismatch = ($exit -ne $null) -and ((($exit -band 4) -ne 0))
            $hasExtras = ($exit -ne $null) -and ((($exit -band 2) -ne 0))

            # Para ser exitoso: el elemento debe existir en destino y no haber errores de copia
            $ok = $exists -and (-not $hasErrors)

            # Si se esperaba copiar archivos (archivo individual o carpeta no vacía) y se forzó reemplazo,
            # DEBE haberse transferido al menos un archivo ($filesCopied = true).
            # Si exit=0 y no se copiaron archivos, no se considera reemplazo exitoso.
            if ($ok) {
                if ($fileCount -gt 0 -or -not $isDirectory) {
                    if ($forceOverwrite -and -not $filesCopied) {
                        $ok = $false
                    }
                }
            }

            if (-not $exists) {
                $estadoFinal = 'ERROR'
                $detalleTexto = if ($robocopyErrorMsg) {
                    "ERROR: $robocopyErrorMsg (Elemento no encontrado en destino)"
                }
                else {
                    "ERROR: Código Robocopy $exit - No se encontró el elemento en destino tras la copia"
                }
            }
            elseif ($hasErrors) {
                $estadoFinal = 'ERROR'
                $detalleTexto = if ($robocopyErrorMsg) {
                    $robocopyErrorMsg
                }
                elseif ($exit -eq 8 -or (($exit -band 8) -ne 0)) {
                    'ERROR: Archivos bloqueados o sin permisos de escritura (Código 8)'
                }
                elseif ($exit -ge 16 -or (($exit -band 16) -ne 0)) {
                    'ERROR: Fallo grave de Robocopy / ruta inaccesible (Código 16)'
                }
                else {
                    "ERROR: Fallo en transferencia (Código Robocopy $exit)"
                }
            }
            elseif (-not $ok) {
                $estadoFinal = 'ERROR'
                if (-not $filesCopied) {
                    if ($exit -eq 0) {
                        $detalleTexto = 'ERROR: No se transfirió el archivo (Robocopy lo omitió sin cambios)'
                    }
                    elseif ($exit -eq 2) {
                        $detalleTexto = 'ERROR: No se copiaron archivos (Solo existen archivos adicionales en destino)'
                    }
                    elseif ($exit -eq 4) {
                        $detalleTexto = if ($robocopyErrorMsg) { $robocopyErrorMsg } else { 'ERROR: Conflicto de tipo/nombre en destino (Código 4 - Mismatch)' }
                    }
                    else {
                        $detalleTexto = "ERROR: No se copiaron archivos (Código Robocopy $exit)"
                    }
                }
                else {
                    $detalleTexto = "ERROR: Transferencia no verificada (Código Robocopy $exit)"
                }
            }
            else {
                $estadoFinal = 'OK'
                if ($filesCopied) {
                    if ($hasExtras -and $hasMismatch) {
                        $detalleTexto = 'OK (Copiado y reemplazado con advertencia de extras y no coincidentes)'
                    }
                    elseif ($hasExtras) {
                        $detalleTexto = 'OK (Copiado y reemplazado con archivos adicionales en destino)'
                    }
                    elseif ($hasMismatch) {
                        $detalleTexto = 'OK (Copiado y reemplazado con advertencia de no coincidencia)'
                    }
                    else {
                        $detalleTexto = 'OK (Copiado y reemplazado exitosamente)'
                    }
                }
                else {
                    # Carpeta vacía
                    $detalleTexto = 'OK (Carpeta vacía sincronizada)'
                }
            }

            $resultados.Add([PSCustomObject]@{
                    Equipo     = $pc
                    Origen     = $sourcePath
                    Destino    = $destPath
                    Tipo       = if ($isDirectory) { 'Carpeta' } else { 'Archivo' }
                    ExitCode   = $exit
                    Verificado = $exists
                    Resultado  = $estadoFinal
                    Detalle    = $detalleTexto
                    Tiempo     = $pcSw.Elapsed.ToString('mm\:ss')
                    Fecha      = $now
                })

            Write-Progress -Id 2 -ParentId 1 -Activity "Copiando a $pc" -Status "Completado ($estadoFinal)" -Completed

        }
        catch {
            $pcSw.Stop()
            if ($proc) {
                try {
                    if (-not $proc.HasExited) {
                        $proc.Kill()
                    }
                    $proc.Close()
                }
                catch {}
                $proc = $null
            }
            if ($tempLog -and (Test-Path -LiteralPath $tempLog)) {
                Remove-Item -LiteralPath $tempLog -Force -ErrorAction SilentlyContinue
            }

            Write-Progress -Id 2 -ParentId 1 -Activity "Copiando a $pc" -Status "Error" -Completed

            $resultados.Add([PSCustomObject]@{
                    Equipo     = $pc
                    Origen     = $sourcePath
                    Destino    = $destRoot
                    Tipo       = if ($isDirectory) { 'Carpeta' } else { 'Archivo' }
                    ExitCode   = $null
                    Verificado = $false
                    Resultado  = 'ERROR'
                    Detalle    = $_.Exception.Message
                    Tiempo     = $pcSw.Elapsed.ToString('mm\:ss')
                    Fecha      = $now
                })
        }

        # Actualizar progreso general al terminar este equipo
        $pctTerminado = [math]::Min(100, [int](($actual / $totalEquipos) * 100))
        Write-Progress -Id 1 -Activity "Despliegue de: $itemName" `
            -Status "Terminado equipo $actual de $totalEquipos ($pctTerminado%)" `
            -PercentComplete $pctTerminado
    }
}
finally {
    # Garantizar el cierre visual de ambas barras de progreso en PowerShell ISE / Consola
    Write-Progress -Id 2 -Activity "Copia" -Completed -ErrorAction SilentlyContinue
    Write-Progress -Id 1 -Activity "Despliegue de: $itemName" -Completed -ErrorAction SilentlyContinue
}

$globalSw.Stop()

# ==============================================================================
# VISUALIZACIÓN DE RESULTADOS Y REPORTE
# ==============================================================================

# 1. Ventana interactiva (Out-GridView)
$resultados |
Sort-Object Equipo |
Out-GridView -Title "Despliegue de Archivos: $itemName ($($resultados.Count) equipos)"

# 2. Salida formateada en Consola
$resultados |
Sort-Object Equipo |
Select-Object Equipo, Tipo, Resultado, ExitCode, Verificado, Tiempo, Detalle |
Format-Table -AutoSize

# 3. Resumen Estadístico
$totalProcesados = $resultados.Count
$totalOK = ($resultados | Where-Object { $_.Resultado -eq 'OK' }).Count
$totalError = ($resultados | Where-Object { $_.Resultado -ne 'OK' }).Count

Write-Host ""
Write-Host "================= RESUMEN FINAL =================" -ForegroundColor Cyan
Write-Host ("Elemento         : {0}" -f $itemName) -ForegroundColor Yellow
Write-Host ("Total Equipos    : {0}" -f $totalProcesados) -ForegroundColor Gray
Write-Host ("Exitosos (OK)    : {0}" -f $totalOK) -ForegroundColor Green
Write-Host ("Fallidos (ERROR) : {0}" -f $totalError) -ForegroundColor $(if ($totalError -gt 0) { 'Red' } else { 'Gray' })
Write-Host ("Tiempo Total     : {0}" -f $globalSw.Elapsed.ToString('mm\:ss')) -ForegroundColor Cyan
Write-Host "=================================================" -ForegroundColor Cyan
Write-Host ""