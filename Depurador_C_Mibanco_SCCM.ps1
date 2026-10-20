# * ==============================================================================
# * DEPURADOR DE DISCO C: - MIBANCO (EJECUCIÓN LOCAL)
# * ==============================================================================

# ? Aclaración: Inicialización de variable de equipo si no fue provista externamente por el llamador
if (-not $ComputerName) {
    $ComputerName = $env:COMPUTERNAME
}

# * Nota importante: Inicio de cronómetro y medición del estado inicial de almacenamiento en C:
$cronometroGlobal = [System.Diagnostics.Stopwatch]::StartNew()
$discoA = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
if (-not $discoA) {
    $discoA = Get-WmiObject Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
}

$TotalGB      = [math]::Round(($discoA.Size / 1GB), 2)
$AntesLibreGB = [math]::Round(($discoA.FreeSpace / 1GB), 2)
$AntesUsadoGB = [math]::Round((($discoA.Size - $discoA.FreeSpace) / 1GB), 2)

Write-Host ""
Write-Host "==========================================================================" -ForegroundColor Cyan
Write-Host "                DEPURADOR DE DISCO C: - MIBANCO                           " -ForegroundColor Yellow
Write-Host "==========================================================================" -ForegroundColor Cyan
Write-Host (" Fecha y Hora       : {0}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss")) -ForegroundColor Gray
Write-Host (" Equipo             : {0}" -f $ComputerName) -ForegroundColor Gray
Write-Host (" Espacio Libre C:   : {0} GB de {1} GB" -f $AntesLibreGB, $TotalGB) -ForegroundColor Gray
Write-Host "==========================================================================" -ForegroundColor Cyan
Write-Host ""

######################################################################################################
If ($ComputerName -like ("*ADN*") -or $ComputerName -like ("*EDN*") -or $ComputerName -like ("*EDR*") -or $ComputerName -like ("*ABS*") -or $ComputerName -like ("*EBS*") -or $ComputerName -like ("*ECP*") -or $ComputerName -like ("*RBS*") -or $ComputerName -like ("*RP*")) {
    Write-Host "--- [FASE 1] Limpieza condicional por perfil de equipo ---" -ForegroundColor Yellow
    Write-Host "  [+] Perfil detectado: Comercial / Operativo ($ComputerName)" -ForegroundColor Green

    #---------------------------------------------------------------------------------------------------------
    #- Elimina los .OST que superan los 7 días
    Write-Host "  [>] Eliminando archivos .OST (> 7 días)..." -ForegroundColor Cyan
    $Archivos_7dias = @(
    "*.ost"
    "*.ost.corrupt"
    )
 
    $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
 
    ForEach($Archivo_7dias in $Archivos_7dias){
        Get-ChildItem -Path "C:\Users" -File -Force -Filter $Archivo_7dias -Recurse |
        Where-Object {
            $_.LastWriteTime -lt (Get-Date).AddDays(-7) -and
            $_.FullName -notmatch $ExcluirEscritorios
            } |
        Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
    }
    #---------------------------------------------------------------------------------------------------------
    #- Elimina los que superan los 60 días
    Write-Host "  [>] Eliminando documentos e imágenes (> 60 días)..." -ForegroundColor Cyan
    $Archivos_60dias = @(
    "*.pdf"
    "*.jpg"
    "*.jpeg"
    "*.png"
    )
 
    $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
 
    ForEach($Archivo_60dias in $Archivos_60dias){
        Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_60dias -Recurse |
        Where-Object {
            $_.CreationTime -lt (Get-Date).AddDays(-60) -and
            $_.FullName -notmatch $ExcluirEscritorios
            } |
        Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
    }
    #---------------------------------------------------------------------------------------------------------
    #- Elimina los que superan los 30 días
    Write-Host "  [>] Eliminando reportes y escaneos (> 30 días)..." -ForegroundColor Cyan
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
 
    ForEach($Archivo_30dias in $Archivos_30dias){
        Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_30dias -Recurse |
        Where-Object {
            $_.CreationTime -lt (Get-Date).AddDays(-30) -and
            $_.FullName -notmatch $ExcluirEscritorios
            } |
        Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
    }
    #---------------------------------------------------------------------------------------------------------
    #- Elimina los que superan los 2 días
    Write-Host "  [>] Eliminando simuladores y temporales (> 2 días)..." -ForegroundColor Cyan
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
 
    ForEach($Archivo_2dias in $Archivos_2dias){
        Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_2dias -Recurse |
        Where-Object {
            $_.CreationTime -lt (Get-Date).AddDays(-2) -and
            $_.FullName -notmatch $ExcluirEscritorios
            } |
        Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
    }
    #---------------------------------------------------------------------------------------------------------
 
 
    #- Limpieza OneDrive
    Write-Host "  [>] Desinstalando OneDrive y depurando caché de usuarios..." -ForegroundColor Cyan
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
    Write-Host "--- [FASE 1] Limpieza condicional por perfil de equipo ---" -ForegroundColor Yellow
    Write-Host "  [+] Perfil detectado: Jefatura / Gerencia / Analista ($ComputerName)" -ForegroundColor Green

    #---------------------------------------------------------------------------------------------------------
    #- Elimina los .OST que superan los 15 días
    Write-Host "  [>] Eliminando archivos .OST (> 15 días)..." -ForegroundColor Cyan
    $Archivos_15dias = @(
    "*.ost"
    "*.ost.corrupt"
    )
 
    $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
 
    ForEach($Archivo_15dias in $Archivos_15dias){
        Get-ChildItem -Path "C:\Users" -File -Force -Filter $Archivo_15dias -Recurse |
        Where-Object {
            $_.LastWriteTime -lt (Get-Date).AddDays(-15) -and
            $_.FullName -notmatch $ExcluirEscritorios
            } |
        Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
    }
    #---------------------------------------------------------------------------------------------------------
    #- Elimina los que superan los 30 días
    Write-Host "  [>] Eliminando reportes y escaneos (> 30 días)..." -ForegroundColor Cyan
    $Archivos_30dias = @(
    "Scanned_from_a_Lexmark_*.pdf"
    "Reporte_integrado*.xlsb"
    "Reporte de avance - Cursos*.xlsx"
    "Untitled_Message*.zip"
    "(Sin asunto)*.zip"
    "Base de Tacticos Inactivos*.xls"
    )
 
    $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
 
    ForEach($Archivo_30dias in $Archivos_30dias){
        Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_30dias -Recurse |
        Where-Object {
            $_.CreationTime -lt (Get-Date).AddDays(-30) -and
            $_.FullName -notmatch $ExcluirEscritorios
            } |
        Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
    }
    #---------------------------------------------------------------------------------------------------------
    #- Elimina los que superan los 90 días
    Write-Host "  [>] Eliminando documentos e imágenes (> 180 días)..." -ForegroundColor Cyan
    $Archivos_180dias = @(
    "*.pdf"
    "*.jpg"
    "*.jpeg"
    "*.png"
    )
 
    $ExcluirEscritorios = '\\(Desktop|Escritorio)\\'
 
    ForEach($Archivo_180dias in $Archivos_180dias){
        Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_180dias -Recurse |
        Where-Object {
            $_.CreationTime -lt (Get-Date).AddDays(-180) -and
            $_.FullName -notmatch $ExcluirEscritorios
            } |
        Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
    }
    #---------------------------------------------------------------------------------------------------------
    #- Elimina los que superan los 2 días
    Write-Host "  [>] Eliminando simuladores y temporales (> 2 días)..." -ForegroundColor Cyan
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
 
    ForEach($Archivo_2dias in $Archivos_2dias){
        Get-ChildItem -Path "C:\Users" -File -Filter $Archivo_2dias -Recurse |
        Where-Object {
            $_.CreationTime -lt (Get-Date).AddDays(-2) -and
            $_.FullName -notmatch $ExcluirEscritorios
            } |
        Remove-Item -Force -ErrorAction SilentlyContinue #-WhatIf
    }
    #---------------------------------------------------------------------------------------------------------
 
 
    # Limpieza OneDrive
    Write-Host "  [>] Desinstalando OneDrive y depurando caché de usuarios..." -ForegroundColor Cyan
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
 
}  Else {
        # * Nota importante: Equipo sin regla específica por siglas
        Write-Host "--- [FASE 1] Limpieza condicional por perfil de equipo ---" -ForegroundColor Yellow
        Write-Host "  [!] Equipo no coincide con perfiles específicos ($ComputerName). Se omiten exclusiones por rol." -ForegroundColor DarkYellow
        # // write-host "$ComputerName#SiglaNoReconocido"
    }
 
 
#########################################################################################################
Write-Host "`n--- [FASE 2] Limpieza de aplicativos y directorios del sistema ---" -ForegroundColor Yellow
Write-Host "  [>] Purgando carpetas temporales de aplicaciones MiBanco..." -ForegroundColor Cyan

#Elimina carpetas de C:\MiBanco
Remove-Item -Path "C:\Mibanco\Aplicativos\Cliente\KBSeguridad\" -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -Path "C:\Mibanco\Aplicativos\Cliente\GlobalProtect\" -Recurse -Force -ErrorAction SilentlyContinue
 
#Elimina carpetas que se reconstruyen
Write-Host "  [>] Purgando directorios del sistema (SoftwareDistribution, Prefetch, Temp, Logs, Diagnosis)..." -ForegroundColor Cyan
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
Write-Host "  [>] Vaciando SoftwareDistribution.old mediante Robocopy espejo..." -ForegroundColor Cyan
$empty = Join-Path $env:TEMP ('empty_' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $empty | Out-Null
robocopy "$empty" "C:\Windows\SoftwareDistribution.old" /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
 
# Eliminar carpeta vacía y la raíz .old
Remove-Item -LiteralPath $empty -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath "C:\Windows\SoftwareDistribution.old" -Recurse -Force -ErrorAction SilentlyContinue
 
#Elimina CCMCACHE
Write-Host "`n--- [FASE 3] Limpieza de caché de cliente SCCM (CCMCACHE) ---" -ForegroundColor Yellow
Write-Host "  [>] Vaciando elementos en cola de UIResource.UIResourceMgr..." -ForegroundColor Cyan
[__comobject]$CCMComObject = New-Object -ComObject 'UIResource.UIResourceMgr'
## Get the CacheElementIDs to delete
$CacheInfo = $CCMComObject.GetCacheInfo().GetCacheElements()
## Remove cache items
ForEach ($CacheItem in $CacheInfo) {
    $null = $CCMComObject.GetCacheInfo().DeleteCacheElement([string]$($CacheItem.CacheElementID))
}
 
#Elimina carpetas que contengan la palabra Topaz en C:\
Write-Host "  [>] Eliminando directorios residuales Topaz y C:\Drivers..." -ForegroundColor Cyan
Get-ChildItem -Path 'C:\' -Directory -Filter 'Topaz*' |
Where-Object { $_.Name -imatch '^topaz.+$' } |
Remove-Item -Recurse -Force
 
#Elimina carpeta C:\Drivers
Remove-Item -Path "C:\Drivers\" -Recurse -Force -ErrorAction SilentlyContinue
 
 
#Elimina cache de cada usuario
Write-Host "`n--- [FASE 4] Limpieza de perfiles y navegadores de usuario ---" -ForegroundColor Yellow
Write-Host "  [>] Purgando caché de Chrome, Edge, Teams, Java y CrashDumps por perfil..." -ForegroundColor Cyan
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
Write-Host "`n--- [FASE 5] Mantenimiento avanzado y compactación del sistema ---" -ForegroundColor Yellow

#Limpia componentes de Windows Update
# * Nota importante: Ejecuta limpieza profunda de la base de componentes de Windows (DISM)
Write-Host "  [>] Ejecutando DISM StartComponentCleanup /ResetBase..." -ForegroundColor Cyan
cmd /c "Dism.exe /online /Cleanup-Image /StartComponentCleanup /ResetBase" -ErrorAction SilentlyContinue | Out-Null
 
#Elimina Papelera de reciclaje
Write-Host "  [>] Vaciando Papelera de reciclaje (\$Recycle.Bin)..." -ForegroundColor Cyan
Clear-RecycleBin -Force 2>$null
Get-ChildItem -Path 'C:\$Recycle.Bin' -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
 
#CleanMgr - Configuracion
Write-Host "  [>] Configurando y ejecutando Liberador de espacio en disco (CleanMgr)..." -ForegroundColor Cyan
Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\*' | % {
    New-ItemProperty -Path $_.PSPath -Name StateFlags1337 -Value 2 -PropertyType DWord -Force | Out-Null
}
 
#CleanMgr - Ejecucion
Start-Process cleanmgr -ArgumentList "/sagerun:1337" -Wait
 
 
#Windows.db - Limpieza
# ! Advertencia: Detención temporal de WSearch para depurar índice de búsqueda Windows.db
Write-Host "  [>] Deteniendo Windows Search y depurando Windows.db..." -ForegroundColor Cyan
stop-service -name WSearch -Force -WarningAction SilentlyContinue
Remove-Item -Path "C:\ProgramData\Microsoft\Search\Data\Applications\Windows\Windows.db" -Recurse -Force -ErrorAction SilentlyContinue
Start-Service -Name WSearch -ErrorAction SilentlyContinue -WarningAction SilentlyContinue 2>$null
Start-Sleep 20
Start-Service -Name WSearch -ErrorAction SilentlyContinue -WarningAction SilentlyContinue 2>$null

$cronometroGlobal.Stop()

# * Nota importante: Medición final de almacenamiento en disco C:
$discoB = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
if (-not $discoB) {
    $discoB = Get-WmiObject Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
}

$DespuesLibreGB     = [math]::Round(($discoB.FreeSpace / 1GB), 2)
$DespuesUsadoGB     = [math]::Round((($discoB.Size - $discoB.FreeSpace) / 1GB), 2)
$EspacioRecuperado  = [math]::Round(($DespuesLibreGB - $AntesLibreGB), 2)
$tiempoTranscurrido = $cronometroGlobal.Elapsed.ToString('mm\:ss')

Write-Host ""
Write-Host "============================ RESUMEN FINAL ============================" -ForegroundColor Cyan
Write-Host (" Equipo                 : {0}" -f $ComputerName) -ForegroundColor Yellow
Write-Host (" Espacio Libre Anterior : {0} GB" -f $AntesLibreGB) -ForegroundColor Gray
Write-Host (" Espacio Libre Actual   : {0} GB" -f $DespuesLibreGB) -ForegroundColor Green
Write-Host (" Espacio Recuperado     : {0} GB" -f $EspacioRecuperado) -ForegroundColor $(if ($EspacioRecuperado -gt 0) { 'Green' } else { 'Yellow' })
Write-Host (" Tiempo de Ejecución    : {0}" -f $tiempoTranscurrido) -ForegroundColor Cyan
Write-Host "=======================================================================" -ForegroundColor Cyan
Write-Host ""

# * Nota importante: Mantiene impresión exacta original para compatibilidad con scripts o monitoreo externo
#Disco - Imprime espacio libre luego de la limpieza
Write-Host "Libre C:"$DespuesLibreGB

# * Nota importante: Retorno del objeto de métricas (permite capturar resultados al ejecutarse remotamente)
[PSCustomObject]@{
    Equipo         = $ComputerName
    TotalGB        = $TotalGB
    AntesLibreGB   = $AntesLibreGB
    DespuesLibreGB = $DespuesLibreGB
    RecuperadoGB   = $EspacioRecuperado
    Estado         = "OK"
    Mensaje        = "Depuración completada exitosamente"
}