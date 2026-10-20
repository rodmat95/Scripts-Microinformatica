# * ==============================================================================
# * CONFIGURACIÓN DEL DESPLIEGUE MASIVO
# * ==============================================================================

<#
# Opción 1: Solicitar el nombre del equipo o IP
$computers = Read-Host "Ingrese el nombre o IP del equipo remoto"
#>

<#
# Opción 2: Generación de equipos por rangos o contadores (ej. agencias o puestos)
$computers = (146..158) | ForEach-Object { "A12NEG01-$_" }
#>

# Opción 3: Lista explícita de equipos o direcciones IP
$computers = @(
    'A12NEG01-146', 'A12NEG01-147'
)

# * ==============================================================================
# * VALIDACIÓN PREVIA (FAIL-FAST)
# * ==============================================================================

if (-not $computers -or $computers.Count -eq 0) {
    Write-Host "`n[ERROR FATAL] La lista de equipos `$computers está vacía.`n" -ForegroundColor Red
    return
}

# * ==============================================================================
# * FUNCIONES AUXILIARES DE CONECTIVIDAD
# * ==============================================================================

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

# * ==============================================================================
# * BLOQUE DE DEPURACIÓN AUTÓNOMO (LÓGICA INTACTA E INDEPENDIENTE)
# * ==============================================================================

$ScriptBlockDepuracion = {
    $ComputerName = $env:COMPUTERNAME

    # * Nota importante: Medición inicial de almacenamiento en disco C:
    $discoA = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
    if (-not $discoA) {
        $discoA = Get-WmiObject Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
    }

    $TotalGB = [math]::Round(($discoA.Size / 1GB), 2)
    $AntesLibreGB = [math]::Round(($discoA.FreeSpace / 1GB), 2)
    $AntesUsadoGB = [math]::Round((($discoA.Size - $discoA.FreeSpace) / 1GB), 2)

    ######################################################################################################
    If ($ComputerName -like ("*ADN*") -or $ComputerName -like ("*EDN*") -or $ComputerName -like ("*EDR*") -or $ComputerName -like ("*ABS*") -or $ComputerName -like ("*EBS*") -or $ComputerName -like ("*ECP*") -or $ComputerName -like ("*RBS*") -or $ComputerName -like ("*RP*")) {
        #---------------------------------------------------------------------------------------------------------
        #- Elimina los .OST que superan los 7 días
        $Archivos_7dias = @(
            "*.ost"
            "*.ost.corrupt"
        )
     
        $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
     
        ForEach ($Archivo_7dias in $Archivos_7dias) {
            Get-ChildItem -Path "C:\Users" -File -Force -Filter $Archivo_7dias -Recurse |
            Where-Object {
                $_.LastWriteTime -lt (Get-Date).AddDays(-7) -and
                $_.FullName -notmatch $ExcluirEscritorios
            } |
            Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
        }
        #---------------------------------------------------------------------------------------------------------
        #- Elimina los que superan los 60 días
        $Archivos_60dias = @(
            "*.pdf"
            "*.jpg"
            "*.jpeg"
            "*.png"
        )
     
        $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
     
        ForEach ($Archivo_60dias in $Archivos_60dias) {
            Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_60dias -Recurse |
            Where-Object {
                $_.CreationTime -lt (Get-Date).AddDays(-60) -and
                $_.FullName -notmatch $ExcluirEscritorios
            } |
            Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
        }
        #---------------------------------------------------------------------------------------------------------
        #- Elimina los que superan los 30 días
        $Archivos_30dias = @(
            "CamScanner*.pdf"
            "PDF Scanner*.pdf"
            "Scan_*.pdf"
            "RCC_*.pdf"
            "ResumenGeneral_*.pdf"
            "Base Vencimientos -*.xlsm"
            "Reporte_integrado_*.xlsb"
            "Reporte de Seguimiento*.xlsm"
            "Scanned_from_a_Lexmark_*.pdf"
            "Reporte_integrado*.xlsb"
            "Reporte de avance - Cursos*.xlsx"
            "Untitled_Message*.zip"
            "(Sin asunto)*.zip"
            "Base de Tacticos Inactivos*.xls"
        )
     
        $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
     
        ForEach ($Archivo_30dias in $Archivos_30dias) {
            Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_30dias -Recurse |
            Where-Object {
                $_.CreationTime -lt (Get-Date).AddDays(-30) -and
                $_.FullName -notmatch $ExcluirEscritorios
            } |
            Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
        }
        #---------------------------------------------------------------------------------------------------------
        #- Elimina los que superan los 2 días
        $Archivos_2dias = @(
            "Simulador_Nuevo_AdN*.zip"
            "Simulador_Lider*.zip"
            "Calculadora Flash*.zip"
            "Simulador_AdN*.zip"
            "Simulador_Líder*.zip"
            "Seguimiento Reporte de Deserci*.zip"
            "jdesktop*.jnlp"
            "*.crdownload"
            "Base de T*.xlsm"
            "Reporte de Gestión de Clientes*.zip"
            "Reporte Cobranza por Indicador al*.xlsb"
            "Reporte de Gestión Lineas & Quintiles*.xlsm"
            "Reporte Conf. de Líneas, Act. EEFF y Relacionamiento*.xlsb"
            "Avance Capacitaciones a clientes*.xlsm"
            "HERRAMIENTAS - DAC*.xlsm"
            "Herramienta Integrada Pasivos*.xlsm"
            "REPORTE MICROSEGUROS CLIENTES*.xlsm"
            "Reporte_integrado*.xlsb"
        )
     
        $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
     
        ForEach ($Archivo_2dias in $Archivos_2dias) {
            Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_2dias -Recurse |
            Where-Object {
                $_.CreationTime -lt (Get-Date).AddDays(-2) -and
                $_.FullName -notmatch $ExcluirEscritorios
            } |
            Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
        }
        #---------------------------------------------------------------------------------------------------------
     
     
        #- Limpieza OneDrive
        $oneDriveSetup = "C:\Windows\SysWOW64\OneDriveSetup.exe"
        if (-not (Test-Path $oneDriveSetup)) {
            $oneDriveSetup = "C:\Windows\System32\OneDriveSetup.exe"
        }
     
        # Desinstala
        Start-Process $oneDriveSetup "/uninstall" -NoNewWindow -Wait
     
     
        #Elimina cache de cada usuario
        Get-ChildItem -Path "C:\Users\" -Directory | ForEach-Object {
            Remove-Item -Path "$($_.FullName)\AppData\Local\Microsoft\OneDrive\*" -Recurse -Force -ErrorAction SilentlyContinue
        }
     
     
    }
    elseIf ($ComputerName -like ("*JBS*") -or $ComputerName -like ("*JN*") -or $ComputerName -like ("*GA*")) {
        #---------------------------------------------------------------------------------------------------------
        #- Elimina los .OST que superan los 15 días
        $Archivos_15dias = @(
            "*.ost"
            "*.ost.corrupt"
        )
     
        $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
     
        ForEach ($Archivo_15dias in $Archivos_15dias) {
            Get-ChildItem -Path "C:\Users" -File -Force -Filter $Archivo_15dias -Recurse |
            Where-Object {
                $_.LastWriteTime -lt (Get-Date).AddDays(-15) -and
                $_.FullName -notmatch $ExcluirEscritorios
            } |
            Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
        }
        #---------------------------------------------------------------------------------------------------------
        #- Elimina los que superan los 30 días
        $Archivos_30dias = @(
            "Scanned_from_a_Lexmark_*.pdf"
            "Reporte_integrado*.xlsb"
            "Reporte de avance - Cursos*.xlsx"
            "Untitled_Message*.zip"
            "(Sin asunto)*.zip"
            "Base de Tacticos Inactivos*.xls"
        )
     
        $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
     
        ForEach ($Archivo_30dias in $Archivos_30dias) {
            Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_30dias -Recurse |
            Where-Object {
                $_.CreationTime -lt (Get-Date).AddDays(-30) -and
                $_.FullName -notmatch $ExcluirEscritorios
            } |
            Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
        }
        #---------------------------------------------------------------------------------------------------------
        #- Elimina los que superan los 90 días
        $Archivos_180dias = @(
            "*.pdf"
            "*.jpg"
            "*.jpeg"
            "*.png"
        )
     
        $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
     
        ForEach ($Archivo_180dias in $Archivos_180dias) {
            Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_180dias -Recurse |
            Where-Object {
                $_.CreationTime -lt (Get-Date).AddDays(-180) -and
                $_.FullName -notmatch $ExcluirEscritorios
            } |
            Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
        }
        #---------------------------------------------------------------------------------------------------------
        #- Elimina los que superan los 2 días
        $Archivos_2dias = @(
            "jdesktop*.jnlp"
            "*.crdownload"
            "Base de T*.xlsm"
            "Calculadora Flash*.zip"
            "Simulador_AdN*.zip"
            "Simulador_Líder*.zip"
            "Reporte de Gestión de Clientes*.zip"
            "1. Detalle Indicadores Comerciales SRA*.zip"
            "1.0. Indicadores SRA (TC, VG, Efec VG)*.zip"
            "1.1. Detalle Indicadores - Ventana Ganadora*.zip"
            "4. Reporte Gestión Comercial*.zip"
            "1.1. Detalle Indicadores - Ventana Ganadora*.xlsm"
            "Reporte Cobranza por Indicador al*.xlsb"
            "Reporte de Gestión Lineas & Quintiles*.xlsm"
            "Reporte Conf. de Líneas, Act. EEFF y Relacionamiento*.xlsb"
            "Avance Capacitaciones a clientes*.xlsm"
            "HERRAMIENTAS - DAC*.xlsm"
            "Herramienta Integrada Pasivos*.xlsm"
            "REPORTE MICROSEGUROS CLIENTES*.xlsm"
            "Reporte_integrado*.xlsb"
            "Base Tácticos - SRA*.xlsm"
            "Herramienta de Consulta -SRA*.xlsx"
            "Reporte Revalidación Consentimiento Uso de Datos*.xlsm"
            "GESTIONES TACTICOS -SRA*.xlsm"
            "Tablero Campaña Fuerza Imparable*.xlsb"
            "Tablero Campaña Fuerza Imparable*.xlsm"
            "Tablero Campaña Fuerza Imparable*.zip"
        )
     
        $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
     
        ForEach ($Archivo_2dias in $Archivos_2dias) {
            Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_2dias -Recurse |
            Where-Object {
                $_.CreationTime -lt (Get-Date).AddDays(-2) -and
                $_.FullName -notmatch $ExcluirEscritorios
            } |
            Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
        }
        #---------------------------------------------------------------------------------------------------------
     
     
        # Limpieza OneDrive
        $oneDriveSetup = "C:\Windows\SysWOW64\OneDriveSetup.exe"
        if (-not (Test-Path $oneDriveSetup)) {
            $oneDriveSetup = "C:\Windows\System32\OneDriveSetup.exe"
        }
     
        # Desinstala
        Start-Process $oneDriveSetup "/uninstall" -NoNewWindow -Wait
     
     
        #Elimina en cada usuario
        Get-ChildItem -Path "C:\Users\" -Directory | ForEach-Object {
            Remove-Item -Path "$($_.FullName)\AppData\Local\Microsoft\OneDrive\*" -Recurse -Force -ErrorAction SilentlyContinue
        }
     
    }
    Else {
        # * Nota importante: Equipo sin regla específica por siglas
        # // write-host "$ComputerName#SiglaNoReconocido"
    }
     
     
    #########################################################################################################
     
    #Elimina carpetas de C:\MiBanco
    Remove-Item -Path "C:\Mibanco\Aplicativos\Cliente\KBSeguridad\" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "C:\Mibanco\Aplicativos\Cliente\GlobalProtect\" -Recurse -Force -ErrorAction SilentlyContinue
     
    #Elimina carpetas que se reconstruyen
    Remove-Item -Path "C:\Windows\SoftwareDistribution\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "C:\Windows\Prefetch\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "C:\Windows\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "C:\Windows\Logs\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "C:\ProgramData\Microsoft\Diagnosis\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "C:\Users\Administrador\Desktop\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "C:\Users\Administrador\Downloads\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "C:\Users\AdmLocalSrvWindows\Desktop\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path "C:\Users\AdmLocalSrvWindows\Downloads\*" -Recurse -Force -ErrorAction SilentlyContinue
    #Elimina carpeta obsoletas
    Remove-Item -Path "C:\ProgramData\Cyvera" -Recurse -Force -ErrorAction SilentlyContinue
     
    # Crear carpeta vacía temporal
    $empty = Join-Path $env:TEMP ('empty_' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $empty | Out-Null
    robocopy "$empty" "C:\Windows\SoftwareDistribution.old" /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
     
    # Eliminar carpeta vacía y la raíz .old
    Remove-Item -LiteralPath $empty -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath "C:\Windows\SoftwareDistribution.old" -Recurse -Force -ErrorAction SilentlyContinue
     
    #Elimina CCMCACHE
    [__comobject]$CCMComObject = New-Object -ComObject 'UIResource.UIResourceMgr'
    ## Get the CacheElementIDs to delete
    $CacheInfo = $CCMComObject.GetCacheInfo().GetCacheElements()
    ## Remove cache items
    ForEach ($CacheItem in $CacheInfo) {
        $null = $CCMComObject.GetCacheInfo().DeleteCacheElement([string]$($CacheItem.CacheElementID))
    }
     
    #Elimina carpetas que contengan la palabra Topaz en C:\
    Get-ChildItem -Path 'C:\' -Directory -Filter 'Topaz*' |
    Where-Object { $_.Name -imatch '^topaz.+$' } |
    Remove-Item -Recurse -Force
     
    #Elimina carpeta C:\Drivers
    Remove-Item -Path "C:\Drivers\" -Recurse -Force -ErrorAction SilentlyContinue
     
     
    #Elimina cache de cada usuario
    Get-ChildItem -Path "C:\Users\" -Directory | ForEach-Object {
        Remove-Item -Path "$($_.FullName)\AppData\Local\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue
     
        Remove-Item -Path "$($_.FullName)\AppData\Local\Google\Chrome\User Data\Default\Cache\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\Google\Chrome\User Data\Default\Code Cache\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\Google\Chrome\User Data\Default\GPUCache\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\Google\Chrome\User Data\Default\ShaderCache\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\Google\Chrome\User Data\Default\Service Worker\CacheStorage\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\Google\Chrome\User Data\Crashpad\reports\*" -Recurse -Force -ErrorAction SilentlyContinue
     
        Remove-Item -Path "$($_.FullName)\AppData\Local\Microsoft\Edge\User Data\Default\Cache\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\Microsoft\Edge\User Data\Default\Code Cache\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\Microsoft\Edge\User Data\Default\GPUCache\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\Microsoft\Edge\User Data\Default\Site Characteristics Database\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\Microsoft\Edge\User Data\Default\Service Worker\CacheStorage\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\Microsoft\Edge\User Data\Default\Session Storage\*" -Recurse -Force -ErrorAction SilentlyContinue
     
        Remove-Item -Path "$($_.FullName)\AppData\Roaming\Microsoft\Teams\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\CrashDumps\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\.jdesktop\userlibrary\default\logs\*" -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path "$($_.FullName)\AppData\Local\CrashDumps\*" -Recurse -Force -ErrorAction SilentlyContinue
    }
     
    ######################################################################################################
     
    #Limpia componentes de Windows Update
    cmd /c "Dism.exe /online /Cleanup-Image /StartComponentCleanup /ResetBase" -ErrorAction SilentlyContinue | Out-Null
     
    #Elimina Papelera de reciclaje
    Clear-RecycleBin -Force 2>$null
    Get-ChildItem -Path 'C:\$Recycle.Bin' -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
     
    #CleanMgr - Configuracion
    Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\*' | % {
        New-ItemProperty -Path $_.PSPath -Name StateFlags1337 -Value 2 -PropertyType DWord -Force | Out-Null
    }
     
    #CleanMgr - Ejecucion
    Start-Process cleanmgr -ArgumentList "/sagerun:1337" -Wait
     
     
    #Windows.db - Limpieza
    stop-service -name WSearch -Force -WarningAction SilentlyContinue
    Remove-Item -Path "C:\ProgramData\Microsoft\Search\Data\Applications\Windows\Windows.db" -Recurse -Force -ErrorAction SilentlyContinue
    Start-Service -Name WSearch -ErrorAction SilentlyContinue -WarningAction SilentlyContinue 2>$null
    Start-Sleep 20
    Start-Service -Name WSearch -ErrorAction SilentlyContinue -WarningAction SilentlyContinue 2>$null

    # * Nota importante: Medición final de almacenamiento en disco C:
    $discoB = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
    if (-not $discoB) {
        $discoB = Get-WmiObject Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
    }

    $DespuesLibreGB = [math]::Round(($discoB.FreeSpace / 1GB), 2)
    $DespuesUsadoGB = [math]::Round((($discoB.Size - $discoB.FreeSpace) / 1GB), 2)
    $RecuperadoGB = [math]::Round(($DespuesLibreGB - $AntesLibreGB), 2)

    [PSCustomObject]@{
        Equipo         = $ComputerName
        TotalGB        = $TotalGB
        AntesLibreGB   = $AntesLibreGB
        DespuesLibreGB = $DespuesLibreGB
        RecuperadoGB   = $RecuperadoGB
        Estado         = "OK"
    }
}

# * ==============================================================================
# * ENCABEZADO Y BUCLE DE DESPLIEGUE CON DOBLE BARRA DE PROGRESO
# * ==============================================================================

$globalSw = [System.Diagnostics.Stopwatch]::StartNew()
$totalEquipos = $computers.Count
$actual = 0
$resultados = New-Object System.Collections.Generic.List[PSCustomObject]

Write-Host ""
Write-Host "===== DESPLIEGUE MASIVO DE DEPURACIÓN DE DISCO C: =====" -ForegroundColor Cyan
Write-Host ("Equipos a procesar : {0}" -f $totalEquipos) -ForegroundColor Yellow
Write-Host ("Fecha de Inicio    : {0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')) -ForegroundColor Gray
Write-Host "=======================================================" -ForegroundColor Cyan
Write-Host ""

try {
    foreach ($pc in $computers) {
        $actual++
        $pcSw = [System.Diagnostics.Stopwatch]::StartNew()
        $now = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')

        # 1. Progreso General (Equipos completados)
        $pctGeneral = [math]::Min(100, [int]((($actual - 1) / $totalEquipos) * 100))
        Write-Progress -Id 1 -Activity "Despliegue Depuración Disco C:" `
            -Status "Equipo $actual de $totalEquipos : $pc (General: $pctGeneral%)" `
            -PercentComplete $pctGeneral

        # 2. Progreso por Equipo: Verificación de conectividad
        Write-Progress -Id 2 -ParentId 1 -Activity "Depurando $pc" `
            -Status "Verificando conexión de red (SMB/WinRM)..." `
            -PercentComplete 10

        try {
            $isLocal = ($pc -in @('localhost', '127.0.0.1', '.', $env:COMPUTERNAME))

            if (-not $isLocal -and -not (Test-HostOnline -ComputerName $pc)) {
                throw "SIN CONEXION: El equipo no responde en los puertos SMB (445) ni WinRM (5985)"
            }

            # Progreso por Equipo: Lanzando depuración remota
            Write-Progress -Id 2 -ParentId 1 -Activity "Depurando $pc" `
                -Status "Ejecutando depuración de disco C:..." `
                -PercentComplete 40

            Write-Host ("[{0}/{1}] Conectando y depurando equipo: {2}..." -f $actual, $totalEquipos, $pc) -ForegroundColor Cyan

            # * Nota importante: Ejecución 100% autónoma en memoria sin depender de archivos externos
            $resultadoRemoto = if ($isLocal) {
                & $ScriptBlockDepuracion
            }
            else {
                Invoke-Command -ComputerName $pc -ScriptBlock $ScriptBlockDepuracion -ErrorAction Stop
            }

            # Progreso por Equipo: Finalizando recolección de métricas
            Write-Progress -Id 2 -ParentId 1 -Activity "Depurando $pc" `
                -Status "Recolectando métricas y finalizando..." `
                -PercentComplete 90

            $pcSw.Stop()

            $resultados.Add([PSCustomObject]@{
                    Equipo         = $pc
                    Estado         = "OK"
                    TotalGB        = $resultadoRemoto.TotalGB
                    AntesLibreGB   = $resultadoRemoto.AntesLibreGB
                    DespuesLibreGB = $resultadoRemoto.DespuesLibreGB
                    RecuperadoGB   = $resultadoRemoto.RecuperadoGB
                    Tiempo         = $pcSw.Elapsed.ToString('mm\:ss')
                    Fecha          = $now
                    Mensaje        = "Depuración completada exitosamente"
                })

            Write-Host ("  [+] {0} completado exitosamente. Espacio Recuperado: {1} GB | Tiempo: {2}" -f $pc, $resultadoRemoto.RecuperadoGB, $pcSw.Elapsed.ToString('mm\:ss')) -ForegroundColor Green
        }
        catch {
            $pcSw.Stop()

            $resultados.Add([PSCustomObject]@{
                    Equipo         = $pc
                    Estado         = "ERROR"
                    TotalGB        = $null
                    AntesLibreGB   = $null
                    DespuesLibreGB = $null
                    RecuperadoGB   = $null
                    Tiempo         = $pcSw.Elapsed.ToString('mm\:ss')
                    Fecha          = $now
                    Mensaje        = $_.Exception.Message
                })

            Write-Host ("  [!] Error en {0}: {1}" -f $pc, $_.Exception.Message) -ForegroundColor Red
        }

        # Actualizar progreso general al terminar este equipo
        $pctTerminado = [math]::Min(100, [int](($actual / $totalEquipos) * 100))
        Write-Progress -Id 1 -Activity "Despliegue Depuración Disco C:" `
            -Status "Terminado equipo $actual de $totalEquipos ($pctTerminado%)" `
            -PercentComplete $pctTerminado
    }
}
finally {
    # Garantizar el cierre visual de ambas barras de progreso
    Write-Progress -Id 2 -Activity "Depuración" -Completed -ErrorAction SilentlyContinue
    Write-Progress -Id 1 -Activity "Despliegue" -Completed -ErrorAction SilentlyContinue
}

$globalSw.Stop()

# * ==============================================================================
# * VISUALIZACIÓN DE RESULTADOS Y REPORTE
# * ==============================================================================

# Formatear vista de datos para reporte
$vistaResultados = $resultados | Select-Object `
    Equipo,
Estado,
@{Name = 'TotalGB'; Expression = { if ($null -ne $_.TotalGB) { "{0:N2}" -f $_.TotalGB } else { "-" } } },
@{Name = 'AntesLibreGB'; Expression = { if ($null -ne $_.AntesLibreGB) { "{0:N2}" -f $_.AntesLibreGB } else { "-" } } },
@{Name = 'DespuesLibreGB'; Expression = { if ($null -ne $_.DespuesLibreGB) { "{0:N2}" -f $_.DespuesLibreGB } else { "-" } } },
@{Name = 'RecuperadoGB'; Expression = { if ($null -ne $_.RecuperadoGB) { "{0:N2}" -f $_.RecuperadoGB } else { "-" } } },
Tiempo,
Fecha,
Mensaje

# 1. Ventana interactiva (Out-GridView)
$vistaResultados |
Sort-Object Equipo |
Out-GridView -Title "Resultado de Depuración Disco C: ($($resultados.Count) equipos)"

# 2. Salida formateada en Consola
$vistaResultados |
Sort-Object Equipo |
Format-Table -AutoSize

# 3. Resumen Estadístico Homologado
$totalProcesados = $resultados.Count
$totalOK = ($resultados | Where-Object { $_.Estado -eq 'OK' }).Count
$totalError = ($resultados | Where-Object { $_.Estado -ne 'OK' }).Count
$totalRecuperado = [math]::Round(($resultados | Where-Object { $_.Estado -eq 'OK' } | Measure-Object -Property RecuperadoGB -Sum).Sum, 2)

Write-Host ""
Write-Host "================= RESUMEN FINAL =================" -ForegroundColor Cyan
Write-Host ("Total Equipos    : {0}" -f $totalProcesados) -ForegroundColor Gray
Write-Host ("Exitosos (OK)    : {0}" -f $totalOK) -ForegroundColor Green
Write-Host ("Fallidos (ERROR) : {0}" -f $totalError) -ForegroundColor $(if ($totalError -gt 0) { 'Red' } else { 'Gray' })
Write-Host ("Total Recuperado : {0} GB" -f $totalRecuperado) -ForegroundColor $(if ($totalRecuperado -gt 0) { 'Green' } else { 'Yellow' })
Write-Host ("Tiempo Total     : {0}" -f $globalSw.Elapsed.ToString('mm\:ss')) -ForegroundColor Cyan
Write-Host "=================================================" -ForegroundColor Cyan
Write-Host ""