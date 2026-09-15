<#
# Contador de equipos por contador
$computers    = (19..38) + (149..163) | ForEach-Object { "A12AVD01-$_" }
#>

# Lista de equipos por contador
$computers    = @(
    'FS816'
)

# Origen LOCAL
$sourcePath   = 'D:\0. Empaquetado\Netskope\Netskope'   # archivo o carpeta

# Ruta destino
$shareRoot    = 'C$'
$relativePath = 'TEMP'   # '' = raíz | 'Tools' = subcarpeta

# Encabezado
$nombre = Split-Path $sourcePath -Leaf
Write-Host "===== Copiado de $nombre a $($computers.Count) equipos =====`n" -ForegroundColor Cyan

# Pre-cálculo del tamaño en origen para medir el avance real de la copia
$totalBytes = 0
if (Test-Path $sourcePath) {
    $sourceItem = Get-Item $sourcePath
    $isDirectory = $sourceItem.PSIsContainer
    if ($isDirectory) {
        $sourceFiles = Get-ChildItem -Path $sourcePath -Recurse -File -ErrorAction SilentlyContinue
        $totalBytes = ($sourceFiles | Measure-Object -Property Length -Sum).Sum
    } else {
        $totalBytes = $sourceItem.Length
    }
}

$totalEquipos = $computers.Count
$actual = 0

$resultados = foreach ($pc in $computers) {
    $actual++

    # 1. Progreso General (Equipos completados previamente)
    $pctGeneral = [math]::Min(100, [int]((($actual - 1) / $totalEquipos) * 100))
    Write-Progress -Id 1 -Activity "Despliegue de: $nombre" `
                   -Status "Equipo $actual de $totalEquipos : $pc (General: $pctGeneral%)" `
                   -PercentComplete $pctGeneral

    $itemName = Split-Path $sourcePath -Leaf

    # Construcción dinámica del destino
    if (-not $relativePath) {
        $destRoot = "\\$pc\$shareRoot"
    } else {
        $destRoot = "\\$pc\$shareRoot\$relativePath"
    }

    $destPath = Join-Path $destRoot $itemName
    $now = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')

    try {
        # Validación origen
        if (-not (Test-Path $sourcePath)) {
            throw "No existe origen LOCAL: $sourcePath"
        }

        # Validación acceso remoto
        if (-not (Test-Path "\\$pc\$shareRoot")) {
            throw "No acceso a \\$pc\$shareRoot"
        }

        # Crear carpeta destino si aplica
        if (-not (Test-Path $destRoot)) {
            New-Item -Path $destRoot -ItemType Directory -Force | Out-Null
        }

        # Sub-barra de progreso inicial para este equipo
        Write-Progress -Id 2 -ParentId 1 -Activity "Copiando datos a $pc" `
                       -Status "Iniciando transferencia de $nombre..." `
                       -PercentComplete 0

        $sw = [System.Diagnostics.Stopwatch]::StartNew()

        if ($isDirectory) {
            # Iniciar robocopy en segundo plano para monitorear transferencia
            $robocopyArgs = "`"$sourcePath`" `"$destPath`" /E /Z /R:2 /W:2 /NFL /NDL /NP"
            $proc = Start-Process -FilePath "robocopy.exe" -ArgumentList $robocopyArgs -NoNewWindow -PassThru

            while (-not $proc.HasExited) {
                $destBytes = (Get-ChildItem -Path $destPath -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
                if ($totalBytes -gt 0 -and $destBytes) {
                    $subPct = [math]::Min(99, [int](($destBytes / $totalBytes) * 100))
                    $mbCopiados = [math]::Round($destBytes / 1MB, 1)
                    $mbTotal    = [math]::Round($totalBytes / 1MB, 1)
                    Write-Progress -Id 2 -ParentId 1 -Activity "Copiando carpeta a $pc" `
                                   -Status "Transfiriendo: $mbCopiados MB de $mbTotal MB ($subPct%) | Tiempo: $($sw.Elapsed.ToString('mm\:ss'))" `
                                   -PercentComplete $subPct
                } else {
                    Write-Progress -Id 2 -ParentId 1 -Activity "Copiando carpeta a $pc" `
                                   -Status "Conectando y transfiriendo archivos ($($sw.Elapsed.ToString('mm\:ss')))..." `
                                   -PercentComplete 0
                }
                Start-Sleep -Milliseconds 800
            }
            $sw.Stop()
            $exit = $proc.ExitCode
            $ok = ($exit -le 7)

        } else {
            # Archivo individual con robocopy
            $sourceDir = Split-Path $sourcePath -Parent
            $sourceFile = Split-Path $sourcePath -Leaf
            $robocopyArgs = "`"$sourceDir`" `"$destRoot`" `"$sourceFile`" /Z /R:2 /W:2 /NFL /NDL /NP"
            $proc = Start-Process -FilePath "robocopy.exe" -ArgumentList $robocopyArgs -NoNewWindow -PassThru

            while (-not $proc.HasExited) {
                $destBytes = if (Test-Path $destPath) { (Get-Item $destPath -ErrorAction SilentlyContinue).Length } else { 0 }
                if ($totalBytes -gt 0 -and $destBytes) {
                    $subPct = [math]::Min(99, [int](($destBytes / $totalBytes) * 100))
                    $mbCopiados = [math]::Round($destBytes / 1MB, 1)
                    $mbTotal    = [math]::Round($totalBytes / 1MB, 1)
                    Write-Progress -Id 2 -ParentId 1 -Activity "Copiando archivo a $pc" `
                                   -Status "Transfiriendo: $mbCopiados MB de $mbTotal MB ($subPct%) | Tiempo: $($sw.Elapsed.ToString('mm\:ss'))" `
                                   -PercentComplete $subPct
                } else {
                    Write-Progress -Id 2 -ParentId 1 -Activity "Copiando archivo a $pc" `
                                   -Status "Transfiriendo ($($sw.Elapsed.ToString('mm\:ss')))..." `
                                   -PercentComplete 0
                }
                Start-Sleep -Milliseconds 500
            }
            $sw.Stop()
            $exit = $proc.ExitCode
            $ok = ($exit -le 7)
        }

        # Cerrar sub-barra para este equipo
        Write-Progress -Id 2 -ParentId 1 -Activity "Copiando datos a $pc" -Status "Completado" -Completed

        # Verificación
        $exists = Test-Path $destPath

        [pscustomobject]@{
            Equipo     = $pc
            Origen     = $sourcePath
            Destino    = $destPath
            Tipo       = if ($isDirectory) { 'Carpeta' } else { 'Archivo' }
            ExitCode   = $exit
            Verificado = $exists
            Resultado  = if ($ok -and $exists) { 'OK' } else { 'ERROR' }
            Fecha      = $now
        }

    } catch {
        Write-Progress -Id 2 -ParentId 1 -Activity "Copiando datos a $pc" -Status "Error" -Completed

        [pscustomobject]@{
            Equipo     = $pc
            Origen     = $sourcePath
            Destino    = $destRoot
            Tipo       = 'N/A'
            ExitCode   = $null
            Verificado = $false
            Resultado  = 'ERROR'
            Mensaje    = $_.Exception.Message
            Fecha      = $now
        }
    }

    # Actualizar progreso general al completar este equipo
    $pctTerminado = [math]::Min(100, [int](($actual / $totalEquipos) * 100))
    Write-Progress -Id 1 -Activity "Despliegue de: $nombre" `
                   -Status "Terminado equipo $actual de $totalEquipos ($pctTerminado%)" `
                   -PercentComplete $pctTerminado
}

Write-Progress -Id 1 -Activity "Despliegue de: $nombre" -Status "Finalizado" -Completed

$resultados | 
Sort-Object Equipo |
Out-GridView -Title "Despliegue de Archivos: $nombre"
Format-Table -AutoSize