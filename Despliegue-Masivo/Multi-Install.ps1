# ==============================================================================
# CONFIGURACIÓN DEL DESPLIEGUE MASIVO
# ==============================================================================

# Opción 1: Generación de equipos por rangos o contadores (ej. AVDs o puestos)
$computers = (19..38) + (149..163) | ForEach-Object { "A12AVD01-$_" }

<#
# Opción 2: Lista explícita de equipos o direcciones IP
$computers = @(
    'P12MIC02', 'P12MIC13', 'P12MIC04'
)
#>

# Componentes de la ruta del instalador (debe residir previamente en el equipo remoto)
$localRoot = 'C:' 
$relativePath = 'Temp\CitrixWorkspaceFullInstaller_2603.10_x64.exe'

# Argumentos de instalación silenciosa (personalizables según el instalador)
$msiArgs = "/qn ALLUSERS=1 /norestart"
$exeArgs = "/silent /noreboot /InstallMSTeamsPlugin=N /InstallZoomPlugin=N /InstallEPAClient=N ADDLOCAL=ReceiverInside,ICA_Client,USB,DesktopViewer,AM,SelfService,WebHelper AutoUpdateCheck=disabled"

# * Nota importante: Tiempo límite de espera por equipo antes de abortar instalador colgado (en minutos)
$timeoutMinutos = 5

# * Nota importante: Timeout ultra-rápido para descartar equipos apagados sin demoras (en milisegundos)
$timeoutConexionMs = 1200

# ==============================================================================
# VALIDACIÓN PREVIA (FAIL-FAST)
# ==============================================================================

if (-not $computers -or $computers.Count -eq 0) {
    Write-Host "`n[ERROR FATAL] La lista de equipos `$computers está vacía.`n" -ForegroundColor Red
    return
}

if ([string]::IsNullOrWhiteSpace($relativePath)) {
    Write-Host "`n[ERROR FATAL] La ruta relativa del instalador no puede estar vacía.`n" -ForegroundColor Red
    return
}

$extValida = [System.IO.Path]::GetExtension($relativePath).ToLower()
if ($extValida -notin @('.msi', '.exe')) {
    Write-Host "`n[ERROR FATAL] Extensión no soportada: '$extValida'. Solo se admite .msi o .exe`n" -ForegroundColor Red
    return
}

# ==============================================================================
# FUNCIONES AUXILIARES DE CONECTIVIDAD (ARQUITECTURA ANTIFALLOS)
# ==============================================================================

function Test-QuickPort {
    <#
    .SYNOPSIS
        Verifica rápidamente si un puerto TCP responde en el equipo destino.
        Evita demoras de 30-45 segundos de timeout de Windows en equipos fuera de línea.
    #>
    param (
        [string]$ComputerName,
        [int]$Port = 445,
        [int]$TimeoutMs = 1200
    )

    try {
        $tcpClient = New-Object System.Net.Sockets.TcpClient
        $iar = $tcpClient.BeginConnect($ComputerName, $Port, $null, $null)
        $wait = $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if (-not $wait) {
            $tcpClient.Close()
            return $false
        }
        $tcpClient.EndConnect($iar)
        $tcpClient.Close()
        return $true
    }
    catch {
        return $false
    }
}

function Test-HostOnline {
    <#
    .SYNOPSIS
        Comprueba conectividad validando puertos SMB (445) o WinRM (5985).
    #>
    param (
        [string]$ComputerName,
        [int]$TimeoutMs = 1200
    )

    # ? Aclaración: Valida si responde SMB (445) o WinRM (5985)
    if (Test-QuickPort -ComputerName $ComputerName -Port 445 -TimeoutMs $TimeoutMs) {
        return $true
    }
    return (Test-QuickPort -ComputerName $ComputerName -Port 5985 -TimeoutMs $TimeoutMs)
}

# ==============================================================================
# BLOQUE DE INSTALACIÓN REMOTO (EJECUCIÓN AISLADA CON TIMEOUT)
# ==============================================================================

$ScriptBlockInstalacion = {
    param($pLocalRoot, $pRelativePath, $pMsiArgs, $pExeArgs, $pTimeoutMinutos)

    $hostname = $env:COMPUTERNAME
    $installer = Join-Path -Path $pLocalRoot -ChildPath $pRelativePath
    $now = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')

    try {
        if (-not (Test-Path -LiteralPath $installer)) {
            throw "No se encuentra el archivo instalador en el destino: $installer"
        }

        $ext = [System.IO.Path]::GetExtension($installer).ToLower()
        $baseName = [System.IO.Path]::GetFileNameWithoutExtension($installer)

        switch ($ext) {
            '.msi' {
                # Log dinámico en la misma carpeta del instalador
                $logDir = Split-Path -Path $installer -Parent
                $logFile = Join-Path -Path $logDir -ChildPath "${baseName}_Install.log"
                $installerArgs = "/i `"$installer`" $pMsiArgs /L*v `"$logFile`""
                $file = "msiexec.exe"
            }
            '.exe' {
                $installerArgs = $pExeArgs
                $file = $installer
            }
            default {
                throw "Tipo de archivo no soportado: $ext"
            }
        }

        # * Nota importante: Ejecutar el instalador con control estricto de timeout para evitar bloqueos indefinidos
        $proc = Start-Process -FilePath $file -ArgumentList $installerArgs -PassThru
        $timeoutMs = $pTimeoutMinutos * 60 * 1000
        $finalizo = $proc.WaitForExit($timeoutMs)

        if (-not $finalizo) {
            # ! Alerta: Tiempo límite excedido. Se fuerzan cierres para no dejar procesos zombis colgados.
            Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
            Get-Process -Name 'CitrixWorkspaceApp', 'msiexec', 'TrolleyExpress' -ErrorAction SilentlyContinue |
            Stop-Process -Force -ErrorAction SilentlyContinue
            throw "TIMEOUT: La instalación superó los $pTimeoutMinutos minutos y fue abortada para evitar cuelgues."
        }

        $exit = $proc.ExitCode

        # Diagnóstico detallado del código de salida
        $detalleTexto = switch ($exit) {
            0 { 'OK (Instalación completada exitosamente)' }
            3010 { 'OK_REBOOT (Instalación exitosa - Requiere reinicio del equipo)' }
            1602 { 'ERROR (Instalación cancelada por el usuario o directiva)' }
            1603 { 'ERROR (Fallo grave / Error fatal durante la instalación)' }
            1618 { 'ERROR (Ya hay otra instalación de Windows Installer en curso)' }
            1619 { 'ERROR (No se pudo abrir el paquete de instalación)' }
            1638 { 'ERROR (Ya existe otra versión de este producto instalada)' }
            default {
                if ($exit -eq 0) {
                    'OK (Instalación exitosa)'
                }
                else {
                    "ERROR (Código de salida del instalador: $exit)"
                }
            }
        }

        $resultado = switch ($exit) {
            0 { 'OK' }
            3010 { 'OK_REBOOT' }
            default { 'ERROR' }
        }

        [PSCustomObject]@{
            Equipo    = $hostname
            Tipo      = $ext
            Ruta      = $installer
            Comando   = "$file $installerArgs"
            ExitCode  = $exit
            Resultado = $resultado
            Detalle   = $detalleTexto
            Fecha     = $now
        }
    }
    catch {
        [PSCustomObject]@{
            Equipo    = $hostname
            Tipo      = [System.IO.Path]::GetExtension($installer).ToLower()
            Ruta      = $installer
            Comando   = $null
            ExitCode  = $null
            Resultado = 'ERROR'
            Detalle   = $_.Exception.Message
            Fecha     = $now
        }
    }
}

# ==============================================================================
# ENCABEZADO DE CONSOLA
# ==============================================================================

$nombre = Split-Path -Path $relativePath -Leaf
$totalEquipos = $computers.Count
$globalSw = [System.Diagnostics.Stopwatch]::StartNew()
$actual = 0
$resultadosFinales = New-Object System.Collections.Generic.List[PSCustomObject]

$argsStr = if ($extValida -eq '.msi') { $msiArgs } else { $exeArgs }

Write-Host ""
Write-Host "===== DESPLIEGUE MASIVO DE INSTALACIÓN (ANTIFALLOS) =====" -ForegroundColor Cyan
Write-Host "Instalador         : $nombre" -ForegroundColor Yellow
Write-Host ("Ruta Remota        : {0}\{1}" -f $localRoot, $relativePath) -ForegroundColor Gray
Write-Host "Tipo               : $($extValida.ToUpper())" -ForegroundColor Gray
Write-Host "Argumentos         : $argsStr" -ForegroundColor Gray
Write-Host "Equipos a Procesar : $totalEquipos" -ForegroundColor Gray
Write-Host "Timeout por Equipo : $timeoutMinutos minutos" -ForegroundColor Gray
Write-Host ("Fecha de Inicio    : {0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -ForegroundColor Gray
Write-Host "=========================================================" -ForegroundColor Cyan
Write-Host ""

# ==============================================================================
# BUCLE DE DESPLIEGUE SECUENCIAL CON DOBLE BARRA DE PROGRESO JERÁRQUICA
# ==============================================================================

try {
    foreach ($pc in $computers) {
        $actual++
        $pcSw = [System.Diagnostics.Stopwatch]::StartNew()
        $now = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')

        # Contadores dinámicos para el estado general
        $totalOK = ($resultadosFinales | Where-Object { $_.Resultado -in @('OK', 'OK_REBOOT') }).Count
        $totalError = ($resultadosFinales | Where-Object { $_.Resultado -eq 'ERROR' }).Count
        $totalSinConex = ($resultadosFinales | Where-Object { $_.Resultado -eq 'SIN CONEXION' }).Count

        # 1. Barra de Progreso Principal (Id: 1) - Progreso General del Despliegue
        $pctGeneral = [math]::Min(100, [int]((($actual - 1) / $totalEquipos) * 100))
        $statusGeneral = "Equipo $actual de $totalEquipos : $pc ($pctGeneral%) | Éxito: $totalOK | Error: $totalError | Sin Conexión: $totalSinConex | Tiempo: $($globalSw.Elapsed.ToString('mm\:ss'))"
        Write-Progress -Id 1 -Activity "Despliegue Masivo de Instalación: $nombre" `
            -Status $statusGeneral `
            -PercentComplete $pctGeneral

        # 2. Barra de Progreso Secundaria (Id: 2, ParentId: 1) - Fase 1: Conectividad
        Write-Progress -Id 2 -ParentId 1 -Activity "Instalando en $pc" `
            -Status "Fase 1/4: Verificando conectividad de red rápida (SMB/WinRM)..." `
            -PercentComplete 15

        try {
            $isLocal = ($pc -in @('localhost', '127.0.0.1', '.', $env:COMPUTERNAME))

            # * Nota importante: Verificación previa en 1.2s para evitar bloqueos por equipos apagados
            if (-not $isLocal -and -not (Test-HostOnline -ComputerName $pc -TimeoutMs $timeoutConexionMs)) {
                throw "SIN CONEXION: El equipo no responde en los puertos SMB (445) ni WinRM (5985)"
            }

            # Barra Secundaria - Fase 2: Comprobación de sesión y entorno
            Write-Progress -Id 2 -ParentId 1 -Activity "Instalando en $pc" `
                -Status "Fase 2/4: Estableciendo sesión remota y verificando instalador..." `
                -PercentComplete 35

            # Barra Secundaria - Fase 3: Ejecución del instalador con timeout
            Write-Progress -Id 2 -ParentId 1 -Activity "Instalando en $pc" `
                -Status "Fase 3/4: Ejecutando instalador $extValida (Timeout máx: $timeoutMinutos min)..." `
                -PercentComplete 60

            # Ejecución remota protegida
            $res = if ($isLocal) {
                & $ScriptBlockInstalacion $localRoot $relativePath $msiArgs $exeArgs $timeoutMinutos
            }
            else {
                Invoke-Command -ComputerName $pc -ScriptBlock $ScriptBlockInstalacion `
                    -ArgumentList $localRoot, $relativePath, $msiArgs, $exeArgs, $timeoutMinutos `
                    -ErrorAction Stop
            }

            # Barra Secundaria - Fase 4: Finalización del equipo
            Write-Progress -Id 2 -ParentId 1 -Activity "Instalando en $pc" `
                -Status "Fase 4/4: Validando código de salida y finalizando..." `
                -PercentComplete 90

            $pcSw.Stop()

            if ($res) {
                $resultadosFinales.Add($res)

                $color = switch ($res.Resultado) {
                    'OK' { 'Green' }
                    'OK_REBOOT' { 'Yellow' }
                    default { 'Red' }
                }

                Write-Host ("  [{0}] [{1,2}/{2}] {3,-16} | Código: {4,-4} | {5,-9} | {6} | Tiempo: {7}" -f `
                    (Get-Date -Format 'HH:mm:ss'), $actual, $totalEquipos, $pc, $res.ExitCode, $res.Resultado, $res.Detalle, $pcSw.Elapsed.ToString('mm\:ss')) -ForegroundColor $color
            }
        }
        catch {
            $pcSw.Stop()
            $msgError = $_.Exception.Message

            $esSinConex = ($msgError -like "*SIN CONEXION*" -or `
                    $msgError -like "*WinRM*" -or `
                    $msgError -like "*no responde*" -or `
                    $msgError -like "*red*")

            $resultadoEstado = if ($esSinConex) { 'SIN CONEXION' } else { 'ERROR' }

            $falloObj = [PSCustomObject]@{
                Equipo    = $pc
                Tipo      = $extValida
                Ruta      = Join-Path -Path $localRoot -ChildPath $relativePath
                Comando   = $null
                ExitCode  = $null
                Resultado = $resultadoEstado
                Detalle   = $msgError
                Fecha     = $now
            }

            $resultadosFinales.Add($falloObj)

            $colorFallo = if ($esSinConex) { 'DarkRed' } else { 'Red' }
            Write-Host ("  [{0}] [{1,2}/{2}] {3,-16} | {4,-12} | {5} | Tiempo: {6}" -f `
                (Get-Date -Format 'HH:mm:ss'), $actual, $totalEquipos, $pc, $resultadoEstado, $msgError, $pcSw.Elapsed.ToString('mm\:ss')) -ForegroundColor $colorFallo
        }

        # Actualizar visualmente la barra al 100% para este equipo
        Write-Progress -Id 2 -ParentId 1 -Activity "Instalando en $pc" `
            -Status "Completado" `
            -PercentComplete 100
    }
}
finally {
    # * Nota importante: Garantizar el cierre visual de ambas barras de progreso
    Write-Progress -Id 2 -ParentId 1 -Activity "Instalando en Equipos" -Status "Finalizado" -Completed -ErrorAction SilentlyContinue
    Write-Progress -Id 1 -Activity "Despliegue Masivo de Instalación: $nombre" -Status "Finalizado" -Completed -ErrorAction SilentlyContinue
}

$globalSw.Stop()

# ==============================================================================
# VISUALIZACIÓN DE RESULTADOS Y REPORTE
# ==============================================================================

# 1. Ventana interactiva (Out-GridView)
if ($resultadosFinales.Count -gt 0) {
    $resultadosFinales |
    Sort-Object Equipo |
    Out-GridView -Title "Despliegue de Instalación: $nombre ($($resultadosFinales.Count) equipos)"
}

# 2. Salida formateada en Consola
$resultadosFinales |
Sort-Object Equipo |
Select-Object Equipo, Tipo, Resultado, ExitCode, Detalle, Ruta, Fecha |
Format-Table -AutoSize

# 3. Resumen Estadístico Homologado
$totalProcesados = $resultadosFinales.Count
$totalFinalOK = ($resultadosFinales | Where-Object { $_.Resultado -in @('OK', 'OK_REBOOT') }).Count
$totalFinalError = ($resultadosFinales | Where-Object { $_.Resultado -eq 'ERROR' }).Count
$totalFinalSinConex = ($resultadosFinales | Where-Object { $_.Resultado -eq 'SIN CONEXION' }).Count

Write-Host ""
Write-Host "================= RESUMEN FINAL =================" -ForegroundColor Cyan
Write-Host ("Instalador       : {0}" -f $nombre) -ForegroundColor Yellow
Write-Host ("Total Equipos    : {0}" -f $totalProcesados) -ForegroundColor Gray
Write-Host ("Exitosos (OK)    : {0}" -f $totalFinalOK) -ForegroundColor Green
Write-Host ("Fallidos (ERROR) : {0}" -f $totalFinalError) -ForegroundColor $(if ($totalFinalError -gt 0) { 'Red' } else { 'Gray' })
Write-Host ("Sin Conexión     : {0}" -f $totalFinalSinConex) -ForegroundColor $(if ($totalFinalSinConex -gt 0) { 'Yellow' } else { 'Gray' })
Write-Host ("Tiempo Total     : {0}" -f $globalSw.Elapsed.ToString('mm\:ss')) -ForegroundColor Cyan
Write-Host "=================================================" -ForegroundColor Cyan
Write-Host ""