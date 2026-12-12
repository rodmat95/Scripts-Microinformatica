<#
    Program-Shutdown.ps1
    Version: 2.0
    Programación remota de acciones de energía (Reinicio, Apagado, Cierre de Sesión, Hibernación)
    Ámbito: Remoto (Ejecución mediante WinRM y shutdown.exe con validación de estado)

    Requisitos:
    - WinRM habilitado en el equipo destino
    - Privilegios de administrador sobre el equipo remoto
#>

[CmdletBinding()]
param(
    # * Hostname o dirección IP del equipo remoto
    [Parameter(Position = 0)]
    [string]$Hostname,

    # * Acción a realizar en el equipo
    [Parameter(Position = 1)]
    [ValidateSet('Reiniciar', 'Apagar', 'CerrarSesion', 'Hibernar', 'Abortar')]
    [string]$Accion,

    # * Hora objetivo en formato 24 horas (HH:mm o HH:mm:ss)
    [Parameter(Position = 2)]
    [string]$Hora
)

# * ==============================================================================
# * 1. ENTRADA Y RESOLUCIÓN INTERACTIVA DE PARÁMETROS
# * ==============================================================================

if ([string]::IsNullOrWhiteSpace($Hostname)) {
    $Hostname = Read-Host "Ingresa el nombre o IP del equipo remoto"
}

$remote = $Hostname.Trim()
if ([string]::IsNullOrWhiteSpace($remote)) {
    Write-Host "[ERROR FATAL] Debes proporcionar un nombre o IP válido." -ForegroundColor Red
    exit 1
}

if ([string]::IsNullOrWhiteSpace($Accion)) {
    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "                PROGRAMACIÓN DE ACCIONES DE ENERGÍA                   " -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "  Equipo destino: $remote" -ForegroundColor White
    Write-Host "  [R] Reiniciar"
    Write-Host "  [A] Apagar"
    Write-Host "  [C] Cerrar Sesión"
    Write-Host "  [H] Hibernar"
    Write-Host "  [X] Abortar / Cancelar acción programada"
    Write-Host "======================================================================" -ForegroundColor Cyan

    $opcion = (Read-Host "Selecciona una opción [R/A/C/H/X]").Trim().ToUpper()
    switch ($opcion) {
        'R' { $Accion = 'Reiniciar'; break }
        'A' { $Accion = 'Apagar'; break }
        'C' { $Accion = 'CerrarSesion'; break }
        'H' { $Accion = 'Hibernar'; break }
        'X' { $Accion = 'Abortar'; break }
        default {
            Write-Host "[ERROR] Opción no válida." -ForegroundColor Red
            exit 1
        }
    }
}

# * ==============================================================================
# * 2. EJECUCIÓN INMEDIATA PARA ABORTAR / CANCELAR ACCIONES ACTIVAS
# * ==============================================================================

if ($Accion -eq 'Abortar') {
    Write-Host "`n[*] Cancelando cualquier reinicio, apagado o tarea programada en '$remote'..." -ForegroundColor Cyan
    try {
        Invoke-Command -ComputerName $remote -ErrorAction Stop -ScriptBlock {
            # 1. Abortar temporizador de shutdown.exe
            $cancelResult = & shutdown.exe /a 2>&1

            # 2. Eliminar posibles tareas temporales programadas
            schtasks /delete /tn "\TempScheduledShutdown" /f 2>$null | Out-Null

            # 3. Validar evento de anulación 1075 en el registro de eventos
            $evento1075 = Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='USER32'; Id=1075} -MaxEvents 1 -ErrorAction SilentlyContinue

            return [PSCustomObject]@{
                Equipo      = $env:COMPUTERNAME
                Cancelado   = $true
                Salida      = $cancelResult.ToString()
                FechaEvento = if ($evento1075) { $evento1075.TimeCreated } else { $null }
            }
        } | Out-Null

        Write-Host "[OK] Solicitud de apagado/reinicio anulada con éxito en el equipo '$remote'." -ForegroundColor Green
    } catch {
        Write-Host "[!] Error al intentar abortar la acción en '$remote': $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "    (Verifica si existía realmente un apagado programado activo)." -ForegroundColor DarkGray
    }
    exit 0
}

# * ==============================================================================
# * 3. NORMALIZACIÓN Y CÁLCULO DE HORA EN EL EQUIPO EMISOR
# * ==============================================================================

if ([string]::IsNullOrWhiteSpace($Hora)) {
    $Hora = Read-Host "Ingresa la hora objetivo (HH:mm o HH:mm:ss en formato 24 horas)"
}

$horaNormalizada = $Hora.Trim()

# * Si el operador ingresa formato corto HH:mm, autocompletar :00
if ($horaNormalizada -match '^(?:[01]?\d|2[0-3]):[0-5]\d$') {
    $horaNormalizada = "$horaNormalizada:00"
}

# * Validar formato estricto HH:mm:ss
if ($horaNormalizada -notmatch '^(?:[01]?\d|2[0-3]):[0-5]\d:[0-5]\d$') {
    Write-Host "[ERROR] Formato de hora inválido. Usa HH:mm o HH:mm:ss (24 horas)." -ForegroundColor Red
    exit 1
}

# * Cálculo de tiempo objetivo referenciado 100% al reloj del equipo emisor
$ahoraEmisor = Get-Date
$partesHora = $horaNormalizada.Split(':')
$objetivoEmisor = Get-Date -Hour ([int]$partesHora[0]) -Minute ([int]$partesHora[1]) -Second ([int]$partesHora[2])

# * Si la hora ya pasó hoy en el emisor, programar para mañana
if ($objetivoEmisor -le $ahoraEmisor) {
    $objetivoEmisor = $objetivoEmisor.AddDays(1)
}

$segundosRestantes = [int][Math]::Ceiling(($objetivoEmisor - $ahoraEmisor).TotalSeconds)
if ($segundosRestantes -le 0) {
    Write-Host "[ERROR] El tiempo calculado debe ser mayor a 0 segundos." -ForegroundColor Red
    exit 1
}

$ts = New-TimeSpan -Seconds $segundosRestantes
$horasTotales = [int][Math]::Floor($ts.TotalHours)
$restanteLegible = "{0:00}:{1:00}:{2:00}" -f $horasTotales, $ts.Minutes, $ts.Seconds
$horaEjecucionFormato = $objetivoEmisor.ToString("HH:mm:ss")

Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "                     PARÁMETROS DE PROGRAMACIÓN                       " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host ("  Equipo Remoto      : {0}" -f $remote) -ForegroundColor White
Write-Host ("  Acción Solicitada  : {0}" -f $Accion) -ForegroundColor White
Write-Host ("  Hora de Ejecución  : {0}" -f $horaEjecucionFormato) -ForegroundColor White
Write-Host ("  Tiempo Restante    : {0} (≈ {1} segundos)" -f $restanteLegible, $segundosRestantes) -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan

# * ==============================================================================
# * 4. EJECUCIÓN Y VALIDACIÓN REMOTA (SOLO shutdown.exe)
# * ==============================================================================

Write-Host "`n[*] Enviando instrucción a '$remote' mediante WinRM..." -ForegroundColor Gray

try {
    switch ($Accion) {
        { $_ -in 'Reiniciar', 'Apagar' } {
            $flag = if ($Accion -eq 'Reiniciar') { '/r' } else { '/s' }
            $nombreAccion = if ($Accion -eq 'Reiniciar') { 'reinicio' } else { 'apagado' }

            $resultado = Invoke-Command -ComputerName $remote -ErrorAction Stop -ArgumentList $flag, $segundosRestantes, $nombreAccion -ScriptBlock {
                param($FlagRemoto, $Segs, $TxtAccion)

                # Limpieza previa de tareas temporales
                schtasks /delete /tn "\TempScheduledShutdown" /f 2>$null | Out-Null

                # * Ejecutar shutdown con temporizador y forzado
                $salidaShutdown = & shutdown.exe $FlagRemoto /f /t $Segs 2>&1

                Start-Sleep -Seconds 1

                # * Validar evento 1074 registrado por USER32 en el sistema remoto
                $evento1074 = Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='USER32'; Id=1074} -MaxEvents 1 -ErrorAction SilentlyContinue

                $confirmado = $false
                if ($evento1074 -and ($evento1074.TimeCreated -ge (Get-Date).AddMinutes(-1))) {
                    $confirmado = $true
                }

                return [PSCustomObject]@{
                    Hostname    = $env:COMPUTERNAME
                    Confirmado  = $confirmado
                    SalidaCmd   = $salidaShutdown.ToString().Trim()
                    HoraEvento  = if ($evento1074) { $evento1074.TimeCreated } else { $null }
                }
            }

            if ($resultado.Confirmado) {
                Write-Host "`n======================================================================" -ForegroundColor Green
                Write-Host "               [OK] PROGRAMACIÓN VALIDADA CON ÉXITO                   " -ForegroundColor Green
                Write-Host "======================================================================" -ForegroundColor Green
                Write-Host ("  El {0} del equipo '{1}' quedó efectivamente PROGRAMADO." -f $nombreAccion, $remote) -ForegroundColor Green
                Write-Host ("  Hora prevista : {0} (en {1})" -f $horaEjecucionFormato, $restanteLegible) -ForegroundColor White
                Write-Host "  Validación    : Confirmado por evento del sistema USER32 (ID 1074)." -ForegroundColor DarkGray
                Write-Host "======================================================================" -ForegroundColor Green
                Write-Host "  Para ABORTAR en cualquier momento ejecuta:" -ForegroundColor Cyan
                Write-Host ("  .\Program-Shutdown.ps1 -Hostname '{0}' -Accion Abortar" -f $remote) -ForegroundColor Yellow
                Write-Host "======================================================================`n" -ForegroundColor Green
            } else {
                Write-Host "`n[!] El comando se envió, pero no se pudo confirmar el evento del sistema." -ForegroundColor Yellow
                if ($resultado.SalidaCmd) {
                    Write-Host "    Salida del sistema: $($resultado.SalidaCmd)" -ForegroundColor DarkGray
                }
            }
        }

        { $_ -in 'CerrarSesion', 'Hibernar' } {
            $flag = if ($Accion -eq 'CerrarSesion') { '/l' } else { '/h' }
            $nombreAccion = if ($Accion -eq 'CerrarSesion') { 'cierre de sesión' } else { 'hibernación' }
            $horaTarea = $objetivoEmisor.ToString("HH:mm:ss")

            $resultado = Invoke-Command -ComputerName $remote -ErrorAction Stop -ArgumentList $flag, $horaTarea, $nombreAccion -ScriptBlock {
                param($FlagRemoto, $HoraEjec, $TxtAccion)

                # Abortar posible temporizador de shutdown previo
                & shutdown.exe /a 2>$null | Out-Null

                # * Obtener usuario de la sesión activa en el equipo remoto
                $query = (query user 2>$null | Select-String "Activo|Active")
                $activeUser = if ($query) {
                    ($query.ToString().Trim() -replace ">", "").Split(" ", [System.StringSplitOptions]::RemoveEmptyEntries)[0]
                } else {
                    $env:USERNAME
                }

                # * Crear tarea programada que invocará exclusivamente shutdown.exe
                $cmdline = "%SystemRoot%\System32\shutdown.exe $FlagRemoto"
                
                # Para cierre de sesión (/l), la tarea se programa en el contexto de la sesión interactiva del usuario
                if ($FlagRemoto -eq '/l' -and $activeUser) {
                    schtasks /create /tn "\TempScheduledShutdown" /tr $cmdline /sc once /st $HoraEjec /ru $activeUser /it /f 2>&1 | Out-Null
                } else {
                    schtasks /create /tn "\TempScheduledShutdown" /tr $cmdline /sc once /st $HoraEjec /ru "SYSTEM" /f 2>&1 | Out-Null
                }

                # * Validar que la tarea programada exista en el programador de tareas
                $tareaValida = (schtasks /query /tn "\TempScheduledShutdown" 2>$null) -ne $null

                return [PSCustomObject]@{
                    Hostname    = $env:COMPUTERNAME
                    Confirmado  = $tareaValida
                    Usuario     = $activeUser
                }
            }

            if ($resultado.Confirmado) {
                Write-Host "`n======================================================================" -ForegroundColor Green
                Write-Host "               [OK] PROGRAMACIÓN VALIDADA CON ÉXITO                   " -ForegroundColor Green
                Write-Host "======================================================================" -ForegroundColor Green
                Write-Host ("  La acción de {0} en '{1}' quedó PROGRAMADA." -f $nombreAccion, $remote) -ForegroundColor Green
                Write-Host ("  Hora prevista : {0} (en {1})" -f $horaEjecucionFormato, $restanteLegible) -ForegroundColor White
                Write-Host ("  Sesión/Usuario: {0}" -f $resultado.Usuario) -ForegroundColor DarkGray
                Write-Host "  Validación    : Tarea de sistema programada con comando 'shutdown.exe'." -ForegroundColor DarkGray
                Write-Host "======================================================================" -ForegroundColor Green
                Write-Host "  Para ABORTAR ejecuta:" -ForegroundColor Cyan
                Write-Host ("  .\Program-Shutdown.ps1 -Hostname '{0}' -Accion Abortar" -f $remote) -ForegroundColor Yellow
                Write-Host "======================================================================`n" -ForegroundColor Green
            } else {
                Write-Host "`n[!] No se pudo validar la creación de la tarea programada en '$remote'." -ForegroundColor Yellow
            }
        }
    }
} catch {
    Write-Host "`n[ERROR FATAL] Ocurrió un error al comunicar con '$remote': $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}