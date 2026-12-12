<#
    Validar-DeviceIntune.ps1
    Version: 1.1
    Editor: Stefanini - Rodrigo Ortiz
    Descripción: Script complementario e independiente a 'Validar-EvidenciasJoinAD.ps1'.
                 Consulta Microsoft Graph / Intune / Entra ID para auditar:
                 1. Fecha de registro / enrolamiento del equipo en Intune / Entra ID.
                 2. Validación de vigencia: Comprueba que la fecha de registro en la nube
                    sea IGUAL o POSTERIOR a la fecha de subida al Active Directory (Join AD),
                    evitando validar registros o llaves BitLocker obsoletas de instalaciones previas.
                 3. DisplayName del Usuario Primario asignado al equipo.
                 4. Presencia de las 2 llaves de recuperación BitLocker:
                    - Unidad de Sistema Operativo (Operating System Drive)
                    - Unidad de Datos Fijos (Fixed Data Drive)
    
    Requisitos:
    - Windows PowerShell 5.1
    - Módulo 'Microsoft.Graph.Authentication' (o metapaquete 'Microsoft.Graph')
    - Permisos/Scopes de Graph:
      * 'DeviceManagementManagedDevices.Read.All' (Metadatos de Intune, Usuario Primario, Fecha de Registro)
      * 'BitlockerKey.ReadBasic.All' o 'BitlockerKey.Read.All' (Lectura de llaves BitLocker)
#>

[CmdletBinding(DefaultParameterSetName = "Parametros")]
param (
    # Hostname(s) a evaluar directamente (acepta valores por coma o por canalización de tubería / Pipeline)
    [Parameter(ParameterSetName = "Parametros", ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
    [Alias("Name", "DeviceName")]
    [string[]]$Hostname,

    # Ruta a un archivo CSV generado previamente por Validar-EvidenciasJoinAD.ps1 (ej: C:\TEMP\ReporteJoinAD.csv)
    [Parameter(ParameterSetName = "DesdeCsv")]
    [string]$RutaCsv,

    # Consultar equipos creados en Active Directory (replica la lógica de Validar-EvidenciasJoinAD.ps1)
    [Parameter(ParameterSetName = "DesdeAD")]
    [switch]$ConsultarAD,

    # Rango manual de fechas opcional (para consulta en AD o en Intune)
    [Parameter()]
    [datetime]$FechaInicioManual,

    [Parameter()]
    [datetime]$FechaFinManual,

    # Ruta de exportación a archivo CSV con los resultados consolidados de Graph / Intune
    [Parameter()]
    [string]$ExportarCsv = "C:\TEMP\ReporteIntune.csv",

    # Scopes solicitados al autenticarse en Microsoft Graph
    [Parameter()]
    [string[]]$Scopes = @("DeviceManagementManagedDevices.Read.All", "BitlockerKey.Read.All"),

    # Forzar inicio de sesión interactivo incluso si ya existe un contexto activo de Graph
    [Parameter()]
    [switch]$ForzarReconexion,

    # Modo interactivo (solicita datos si se ejecuta el script sin parámetros)
    [Parameter(ParameterSetName = "Interactivo")]
    [switch]$Interactivo
)

begin {
    $ErrorActionPreference = "Stop"

    # ==============================================================================
    # 1. VERIFICACIÓN DEL MÓDULO MICROSOFT.GRAPH
    # ==============================================================================
    function Test-GraphModuleAvailable {
        $moduloAuth = Get-Module -ListAvailable -Name "Microsoft.Graph.Authentication"
        $moduloFull = Get-Module -ListAvailable -Name "Microsoft.Graph"

        if (-not $moduloAuth -and -not $moduloFull) {
            Write-Host "`n==============================================================================" -ForegroundColor Red
            Write-Host " ERROR: MÓDULO DE MICROSOFT GRAPH NO ENCONTRADO" -ForegroundColor Yellow
            Write-Host "==============================================================================" -ForegroundColor Red
            Write-Host "Este script complementario requiere los módulos de Microsoft.Graph para consultar" -ForegroundColor White
            Write-Host "Intune y las llaves de BitLocker en la nube de Microsoft 365.`n" -ForegroundColor White
            Write-Host "Para instalar los módulos requeridos en este equipo, ejecute en PowerShell:" -ForegroundColor Cyan
            Write-Host "  Install-Module Microsoft.Graph.Authentication, Microsoft.Graph.DeviceManagement, Microsoft.Graph.Identity.SignIns -Scope CurrentUser" -ForegroundColor Green
            Write-Host "O bien el paquete completo:" -ForegroundColor Cyan
            Write-Host "  Install-Module Microsoft.Graph -Scope CurrentUser`n" -ForegroundColor Green
            Write-Host "Nota: 'Validar-EvidenciasJoinAD.ps1' no requiere Graph y puede seguir ejecutándose sin él." -ForegroundColor DarkGray
            Write-Host "==============================================================================`n" -ForegroundColor Red
            return $false
        }
        return $true
    }

    # ==============================================================================
    # 2. CONEXIÓN A MICROSOFT GRAPH
    # ==============================================================================
    function Connect-GraphSession {
        param (
            [string[]]$Permisos,
            [switch]$Forzar
        )

        Import-Module Microsoft.Graph.Authentication -ErrorAction SilentlyContinue

        $contexto = $null
        try {
            $contexto = Get-MgContext -ErrorAction SilentlyContinue
        }
        catch {
            $contexto = $null
        }

        # Comprobar si ya está conectado y tiene los scopes necesarios
        $requiereConectar = $false
        if ($Forzar -or -not $contexto) {
            $requiereConectar = $true
        }
        else {
            # Verificar si faltan scopes críticos en la sesión actual
            $scopesActuales = @($contexto.Scopes)
            foreach ($scope in $Permisos) {
                if ($scopesActuales -notcontains $scope) {
                    Write-Host "La sesión actual no contiene el scope '$scope'. Reconectando..." -ForegroundColor Yellow
                    $requiereConectar = $true
                    break
                }
            }
        }

        if ($requiereConectar) {
            Write-Host "`nIniciando conexión a Microsoft Graph..." -ForegroundColor Cyan
            Write-Host "Scopes requeridos : $($Permisos -join ', ')" -ForegroundColor Gray
            try {
                Connect-MgGraph -Scopes $Permisos -ErrorAction Stop
                $contexto = Get-MgContext
                Write-Host "Autenticación exitosa en Graph como: $($contexto.Account)" -ForegroundColor Green
            }
            catch {
                Write-Host "`n[!] No se pudo conectar a Microsoft Graph: $($_.Exception.Message)" -ForegroundColor Red
                Write-Host "Asegúrese de contar con los roles necesarios en Microsoft Entra ID (Intune Administrator, Helpdesk Admin o Cloud Device Admin).`n" -ForegroundColor Yellow
                throw $_
            }
        }
        else {
            Write-Host "Reutilizando sesión activa de Microsoft Graph: $($contexto.Account)" -ForegroundColor Green
        }
        return $contexto
    }

    # ==============================================================================
    # 3. FUNCIONES DE CONSULTA EN GRAPH / INTUNE / BITLOCKER
    # ==============================================================================
    function Invoke-GraphGet {
        param (
            [string]$Uri
        )
        try {
            $res = Invoke-MgGraphRequest -Method GET -Uri $Uri -ErrorAction Stop
            return $res
        }
        catch {
            return $null
        }
    }

    function ConvertTo-DateTimeRobust {
        param (
            [object]$ValorFecha
        )
        if (-not $ValorFecha) { return $null }
        if ($ValorFecha -is [datetime]) { return $ValorFecha }

        $str = $ValorFecha.ToString().Trim()
        if ([string]::IsNullOrWhiteSpace($str) -or $str -eq "-") { return $null }

        # 1. Parse con la cultura actual (ej: es-PE, dd/MM/yyyy)
        try {
            return [System.DateTime]::Parse($str, [System.Globalization.CultureInfo]::CurrentCulture)
        }
        catch { }

        # 2. Parse con InvariantCulture (ej: yyyy-MM-dd o MM/dd/yyyy)
        try {
            return [System.DateTime]::Parse($str, [System.Globalization.CultureInfo]::InvariantCulture)
        }
        catch { }

        # 3. Parse con español estándar (es-ES)
        try {
            return [System.DateTime]::Parse($str, [System.Globalization.CultureInfo]::GetCultureInfo("es-ES"))
        }
        catch { }

        # 4. Fallback con Get-Date
        try {
            return (Get-Date $str -ErrorAction Stop)
        }
        catch { }

        return $null
    }

    function Get-DeviceAndBitlockerInfo {
        param (
            [string]$EquipoNombre,
            [object]$FechaJoinAD = $null
        )

        $nombreLimpio = $EquipoNombre.Trim()
        if ([string]::IsNullOrWhiteSpace($nombreLimpio)) { return $null }

        $tipo = "Otro"
        if ($nombreLimpio -like "L*") { $tipo = "Laptop" }
        elseif ($nombreLimpio -like "P*") { $tipo = "PC" }

        # Resolver la FechaJoinAD de forma robusta soportando strings con formato regional (dd/MM/yyyy)
        $fechaADResuelta = ConvertTo-DateTimeRobust -ValorFecha $FechaJoinAD

        # Si no se encontró en los datos provistos y el módulo ActiveDirectory está disponible, consultarlo en AD
        if (-not $fechaADResuelta -and (Get-Module -ListAvailable -Name ActiveDirectory)) {
            try {
                $compAD = Get-ADComputer -Identity $nombreLimpio -Properties WhenCreated -ErrorAction SilentlyContinue
                if ($compAD -and $compAD.WhenCreated) {
                    $fechaADResuelta = $compAD.WhenCreated
                }
            }
            catch { }
        }

        $resultado = [PSCustomObject]@{
            Hostname                 = $nombreLimpio
            Tipo                     = $tipo
            FechaJoinAD              = $fechaADResuelta
            FechaRegistro            = $null
            EstadoRegistro           = "Desconocido"
            RegistroVigente          = $false
            EsRegistroAntiguo        = $false
            TotalRegistrosIntune     = 0
            TieneDuplicadosIntune    = $false
            TotalRegistrosEntra      = 0
            TieneDuplicadosEntra     = $false
            RegistradoEnIntune       = "No"
            IntuneDeviceId           = $null
            AzureADDeviceId          = $null
            UsuarioPrimario          = "No asignado"
            UpnUsuarioPrimario       = "N/A"
            FechaRegistroIntune      = $null
            FechaRegistroEntra       = $null
            EstadoCumplimiento       = "Desconocido"
            Modelo                   = "N/A"
            Fabricante               = "N/A"
            NumeroSerie              = "N/A"
            TotalLlavesBitlocker     = 0
            TieneLlaveSO             = "No"
            TieneLlaveDatos          = "No"
            FechaLlaveSO             = $null
            FechaLlaveDatos          = $null
            IdLlaveSO                = $null
            IdLlaveDatos             = $null
            EstadoBitlocker          = "Sin Llaves (0/2)"
            Observaciones            = ""
        }

        # --------------------------------------------------------------------------
        # Paso A: Consultar el equipo en Intune (managedDevices)
        # --------------------------------------------------------------------------
        $managedDevice = $null
        $uriIntune = "https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?`$filter=deviceName eq '$nombreLimpio'&`$select=id,deviceName,azureADDeviceId,userDisplayName,userPrincipalName,enrolledDateTime,complianceState,model,manufacturer,serialNumber,isEncrypted"
        $intuneResp = Invoke-GraphGet -Uri $uriIntune

        if ($intuneResp -and $intuneResp.value -and $intuneResp.value.Count -gt 0) {
            $totalIntune = $intuneResp.value.Count
            $resultado.TotalRegistrosIntune = $totalIntune

            if ($totalIntune -gt 1) {
                $resultado.TieneDuplicadosIntune = $true
                # Ordenar registros por fecha de enrolamiento (enrolledDateTime) descendente para tomar el más reciente
                $intuneOrdenados = @($intuneResp.value | Sort-Object {
                    if ($_.enrolledDateTime) {
                        try { ConvertTo-DateTimeRobust -ValorFecha $_.enrolledDateTime } catch { [datetime]::MinValue }
                    } else { [datetime]::MinValue }
                } -Descending)

                $managedDevice = $intuneOrdenados[0]
                $obsDup = "ALERTA DUPLICADO: Se encontraron $totalIntune registros en Intune para '$nombreLimpio'. Se muestra el más reciente (ID: $($managedDevice.id))."
                $resultado.Observaciones = if ($resultado.Observaciones) { "$($resultado.Observaciones) | $obsDup" } else { $obsDup }
            }
            else {
                $managedDevice = $intuneResp.value[0]
            }
        }

        $azureADDeviceId = $null

        if ($managedDevice) {
            $resultado.RegistradoEnIntune = if ($resultado.TieneDuplicadosIntune) { "Sí (x$($resultado.TotalRegistrosIntune))" } else { "Sí" }
            $resultado.IntuneDeviceId = $managedDevice.id
            $resultado.AzureADDeviceId = $managedDevice.azureADDeviceId
            $azureADDeviceId = $managedDevice.azureADDeviceId

            # Usuario Primario
            if (-not [string]::IsNullOrWhiteSpace($managedDevice.userDisplayName)) {
                $resultado.UsuarioPrimario = $managedDevice.userDisplayName
            }
            if (-not [string]::IsNullOrWhiteSpace($managedDevice.userPrincipalName)) {
                $resultado.UpnUsuarioPrimario = $managedDevice.userPrincipalName
            }

            # Fecha de Registro / Enrolamiento en Intune (convertida a hora local)
            if ($managedDevice.enrolledDateTime) {
                try {
                    $resultado.FechaRegistroIntune = ([datetime]$managedDevice.enrolledDateTime).ToLocalTime()
                }
                catch {
                    $resultado.FechaRegistroIntune = $managedDevice.enrolledDateTime
                }
            }

            $resultado.EstadoCumplimiento = if ($managedDevice.complianceState) { $managedDevice.complianceState } else { "N/A" }
            $resultado.Modelo = if ($managedDevice.model) { $managedDevice.model } else { "N/A" }
            $resultado.Fabricante = if ($managedDevice.manufacturer) { $managedDevice.manufacturer } else { "N/A" }
            $resultado.NumeroSerie = if ($managedDevice.serialNumber) { $managedDevice.serialNumber } else { "N/A" }
        }
        else {
            # Si no está en Intune, buscar directamente en Microsoft Entra ID (Azure AD)
            $uriEntra = "https://graph.microsoft.com/v1.0/devices?`$filter=displayName eq '$nombreLimpio'&`$select=id,deviceId,displayName,registrationDateTime,approximateLastSignInDateTime"
            $entraResp = Invoke-GraphGet -Uri $uriEntra

            if ($entraResp -and $entraResp.value -and $entraResp.value.Count -gt 0) {
                $totalEntra = $entraResp.value.Count
                $resultado.TotalRegistrosEntra = $totalEntra

                $entraDev = $null
                if ($totalEntra -gt 1) {
                    $resultado.TieneDuplicadosEntra = $true
                    $entraOrdenados = @($entraResp.value | Sort-Object {
                        if ($_.registrationDateTime) {
                            try { ConvertTo-DateTimeRobust -ValorFecha $_.registrationDateTime } catch { [datetime]::MinValue }
                        } else { [datetime]::MinValue }
                    } -Descending)

                    $entraDev = $entraOrdenados[0]
                    $obsDupEntra = "ALERTA DUPLICADO ENTRA: Se encontraron $totalEntra registros en Entra ID para '$nombreLimpio'. Mostrando el más reciente."
                    $resultado.Observaciones = if ($resultado.Observaciones) { "$($resultado.Observaciones) | $obsDupEntra" } else { $obsDupEntra }
                }
                else {
                    $entraDev = $entraResp.value[0]
                }

                $resultado.AzureADDeviceId = $entraDev.deviceId
                $azureADDeviceId = $entraDev.deviceId
                if (-not $resultado.Observaciones.Contains("ALERTA DUPLICADO")) {
                    $resultado.Observaciones = "Presente en Entra ID, sin enrolamiento en Intune"
                }

                if ($entraDev.registrationDateTime) {
                    try {
                        $resultado.FechaRegistroEntra = ([datetime]$entraDev.registrationDateTime).ToLocalTime()
                    }
                    catch {
                        $resultado.FechaRegistroEntra = $entraDev.registrationDateTime
                    }
                }

                # Consultar propietario registrado en Entra ID si existe
                $uriOwners = "https://graph.microsoft.com/v1.0/devices/$($entraDev.id)/registeredOwners?`$select=displayName,userPrincipalName"
                $ownersResp = Invoke-GraphGet -Uri $uriOwners
                if ($ownersResp -and $ownersResp.value -and $ownersResp.value.Count -gt 0) {
                    $resultado.UsuarioPrimario = $ownersResp.value[0].displayName
                    $resultado.UpnUsuarioPrimario = $ownersResp.value[0].userPrincipalName
                }
            }
            else {
                $resultado.Observaciones = "No encontrado en Intune ni en Microsoft Entra ID"
                $resultado.EstadoBitlocker = "No Encontrado"
                $resultado.EstadoRegistro = "No Encontrado"
                return $resultado
            }
        }

        # --------------------------------------------------------------------------
        # Paso B: Determinar Fecha de Registro Efectiva y Validar Vigencia vs Join AD
        # --------------------------------------------------------------------------
        $fechaRegistroEfectiva = if ($resultado.FechaRegistroIntune) { $resultado.FechaRegistroIntune } else { $resultado.FechaRegistroEntra }
        $resultado.FechaRegistro = $fechaRegistroEfectiva

        if ($resultado.FechaJoinAD -and $fechaRegistroEfectiva) {
            # Compara a nivel de fecha: si el registro en Intune ocurrió el mismo día o después del Join AD
            if ($fechaRegistroEfectiva.Date -ge $resultado.FechaJoinAD.Date) {
                $resultado.RegistroVigente = $true
                $resultado.EsRegistroAntiguo = $false
                $resultado.EstadoRegistro = "Vigente (OK)"
            }
            else {
                $resultado.RegistroVigente = $false
                $resultado.EsRegistroAntiguo = $true
                $resultado.EstadoRegistro = "Registro Antiguo"
                $obsAntiguo = "Registro en nube ($($fechaRegistroEfectiva.ToString('yyyy-MM-dd'))) PREVIO a Join AD ($($resultado.FechaJoinAD.ToString('yyyy-MM-dd')))"
                $resultado.Observaciones = if ($resultado.Observaciones) { "$($resultado.Observaciones) | $obsAntiguo" } else { $obsAntiguo }
            }
        }
        elseif (-not $resultado.FechaJoinAD -and $fechaRegistroEfectiva) {
            $resultado.RegistroVigente = $null
            $resultado.EstadoRegistro = "Sin Fecha AD"
        }
        else {
            $resultado.RegistroVigente = $false
            $resultado.EstadoRegistro = "No Registrado"
        }

        # --------------------------------------------------------------------------
        # Paso C: Consultar Llaves de Recuperación BitLocker
        # --------------------------------------------------------------------------
        if (-not [string]::IsNullOrWhiteSpace($azureADDeviceId)) {
            $uriBitlocker = "https://graph.microsoft.com/v1.0/informationProtection/bitlocker/recoveryKeys?`$filter=deviceId eq '$azureADDeviceId'&`$select=id,createdDateTime,deviceId,volumeType"
            $bitlockerResp = Invoke-GraphGet -Uri $uriBitlocker

            $llaves = @()
            if ($bitlockerResp -and $bitlockerResp.value) {
                $llaves = @($bitlockerResp.value)
            }

            $resultado.TotalLlavesBitlocker = $llaves.Count

            # Identificar llaves por tipo de volumen:
            # 1 u 'operatingSystemVolume': Unidad de Sistema Operativo
            # 2 o 'fixedDataVolume': Unidad de Datos Fijos
            $llavesSO = @($llaves | Where-Object { $_.volumeType -eq 1 -or $_.volumeType -eq "operatingSystemVolume" })
            $llavesDatos = @($llaves | Where-Object { $_.volumeType -eq 2 -or $_.volumeType -eq "fixedDataVolume" })

            if ($llavesSO.Count -gt 0) {
                $resultado.TieneLlaveSO = "Sí"
                $soOrdenadas = $llavesSO | Sort-Object createdDateTime -Descending
                $masRecienteSO = $soOrdenadas[0]
                $resultado.IdLlaveSO = $masRecienteSO.id
                if ($masRecienteSO.createdDateTime) {
                    try {
                        $resultado.FechaLlaveSO = ([datetime]$masRecienteSO.createdDateTime).ToLocalTime()
                    }
                    catch {
                        $resultado.FechaLlaveSO = $masRecienteSO.createdDateTime
                    }
                }
            }

            if ($llavesDatos.Count -gt 0) {
                $resultado.TieneLlaveDatos = "Sí"
                $datosOrdenadas = $llavesDatos | Sort-Object createdDateTime -Descending
                $masRecienteDatos = $datosOrdenadas[0]
                $resultado.IdLlaveDatos = $masRecienteDatos.id
                if ($masRecienteDatos.createdDateTime) {
                    try {
                        $resultado.FechaLlaveDatos = ([datetime]$masRecienteDatos.createdDateTime).ToLocalTime()
                    }
                    catch {
                        $resultado.FechaLlaveDatos = $masRecienteDatos.createdDateTime
                    }
                }
            }

            # Clasificación de cumplimiento de las 2 llaves
            if ($resultado.TieneLlaveSO -eq "Sí" -and $resultado.TieneLlaveDatos -eq "Sí") {
                if ($resultado.EsRegistroAntiguo) {
                    $resultado.EstadoBitlocker = "Obsoleto (2/2 Llaves Antiguas)"
                }
                elseif ($llaves.Count -eq 2) {
                    $resultado.EstadoBitlocker = "Completo (2/2: SO y Datos)"
                }
                else {
                    $resultado.EstadoBitlocker = "Completo ($($llaves.Count) llaves: SO y Datos OK)"
                }
            }
            elseif ($resultado.TieneLlaveSO -eq "Sí" -and $resultado.TieneLlaveDatos -eq "No") {
                $resultado.EstadoBitlocker = if ($resultado.EsRegistroAntiguo) { "Obsoleto (Solo SO Antiguo)" } else { "Incompleto (Falta Datos - 1/2)" }
            }
            elseif ($resultado.TieneLlaveSO -eq "No" -and $resultado.TieneLlaveDatos -eq "Sí") {
                $resultado.EstadoBitlocker = if ($resultado.EsRegistroAntiguo) { "Obsoleto (Solo Datos Antiguo)" } else { "Incompleto (Falta SO - 1/2)" }
            }
            else {
                $resultado.EstadoBitlocker = "Sin Llaves (0/2)"
            }
        }
        else {
            $resultado.EstadoBitlocker = "Sin DeviceID Entra"
        }

        return $resultado
    }

    # ==============================================================================
    # 4. RESOLUCIÓN DE RANGO DE FECHAS (EQUIVALENTE A VALIDAR-EVIDENCIASJOINAD)
    # ==============================================================================
    function Get-DateRangeCriteria {
        param (
            [datetime]$InicioManual,
            [datetime]$FinManual
        )

        $hoy = (Get-Date).Date
        if ($InicioManual -and $FinManual) {
            return [PSCustomObject]@{
                Inicio = $InicioManual
                Fin    = $FinManual
                Texto  = "Rango manual: $($InicioManual.ToString('yyyy-MM-dd')) al $($FinManual.ToString('yyyy-MM-dd'))"
            }
        }
        elseif ($hoy.DayOfWeek -eq [System.DayOfWeek]::Monday) {
            $inicio = $hoy.AddDays(-3)
            $fin = $hoy
            return [PSCustomObject]@{
                Inicio = $inicio
                Fin    = $fin
                Texto  = "Lunes detectado: Evaluando desde el Viernes ($($inicio.ToString('yyyy-MM-dd'))) hasta el Domingo"
            }
        }
        else {
            $inicio = $hoy.AddDays(-1)
            $fin = $hoy
            return [PSCustomObject]@{
                Inicio = $inicio
                Fin    = $fin
                Texto  = "Evaluando día anterior: $($inicio.ToString('yyyy-MM-dd'))"
            }
        }
    }

    # ==============================================================================
    # 5. MENÚ INTERACTIVO (SI SE EJECUTA SIN PARÁMETROS O CON -Interactivo)
    # ==============================================================================
    $listaEquiposAProcesar = [System.Collections.Generic.List[string]]::new()
    $mapaFechasAD = @{}
    $origenDatosTexto = ""

    # Validar presencia del módulo
    $script:moduloGraphDisponible = Test-GraphModuleAvailable
    if (-not $script:moduloGraphDisponible) {
        return
    }

    # Determinar modo de ejecución
    $modoInteractivoRequerido = $false
    if ($PSCmdlet.ParameterSetName -eq "Interactivo" -or 
        ($PSCmdlet.ParameterSetName -eq "Parametros" -and (-not $Hostname -or $Hostname.Count -eq 0) -and -not $RutaCsv -and -not $ConsultarAD)) {
        $modoInteractivoRequerido = $true
    }

    if ($modoInteractivoRequerido) {
        Write-Host "`n==============================================================================" -ForegroundColor Cyan
        Write-Host " VALIDACIÓN DE EQUIPOS EN MICROSOFT GRAPH / INTUNE" -ForegroundColor Yellow
        Write-Host " Stefanini - Script Complementario a Validar-EvidenciasJoinAD" -ForegroundColor Cyan
        Write-Host "==============================================================================" -ForegroundColor Cyan
        Write-Host " 1. Consultar por Hostname específico (ej: P189JBS01, LP5CD12345)" -ForegroundColor White
        Write-Host " 2. Cargar equipos desde reporte CSV generado (ej: C:\TEMP\ReporteJoinAD.csv)" -ForegroundColor White
        Write-Host " 3. Consultar equipos creados en Active Directory (según rango de fechas)" -ForegroundColor White
        Write-Host " 4. Consultar equipos directamente registrados en Intune (según rango de fechas)" -ForegroundColor White
        Write-Host " 5. Salir" -ForegroundColor DarkGray
        Write-Host "==============================================================================" -ForegroundColor Cyan

        $opcion = Read-Host "Seleccione una opción (1-5)"
        switch ($opcion.Trim()) {
            "1" {
                $entrada = Read-Host "`nIngrese el o los hostnames separados por coma (ej: P189JBS01, LP01234)"
                if (-not [string]::IsNullOrWhiteSpace($entrada)) {
                    $separados = $entrada -split ','
                    foreach ($e in $separados) {
                        if (-not [string]::IsNullOrWhiteSpace($e)) {
                            $listaEquiposAProcesar.Add($e.Trim().ToUpper())
                        }
                    }
                }
                $origenDatosTexto = "Ingreso manual de hostnames ($($listaEquiposAProcesar.Count) equipos)"
            }
            "2" {
                $rutaIngresada = Read-Host "`nIngrese la ruta del archivo CSV [Por defecto: C:\TEMP\ReporteJoinAD.csv]"
                if ([string]::IsNullOrWhiteSpace($rutaIngresada)) {
                    $rutaIngresada = "C:\TEMP\ReporteJoinAD.csv"
                }
                $RutaCsv = $rutaIngresada
            }
            "3" {
                $ConsultarAD = $true
            }
            "4" {
                $script:consultarIntuneFechas = $true
            }
            default {
                Write-Host "Operación cancelada por el usuario.`n" -ForegroundColor Yellow
                return
            }
        }
    }
}

process {
    # Acumular hostnames pasados por parámetro o pipeline
    if ($Hostname) {
        foreach ($h in $Hostname) {
            if (-not [string]::IsNullOrWhiteSpace($h)) {
                $listaEquiposAProcesar.Add($h.Trim().ToUpper())
            }
        }
    }
}

end {
    if (-not $script:moduloGraphDisponible) {
        return
    }

    # Si no se capturaron equipos directos, procesar según parámetros
    if ($RutaCsv) {
        if (-not (Test-Path -LiteralPath $RutaCsv -PathType Leaf)) {
            Write-Error "No se encontró el archivo CSV en la ruta especificada: '$RutaCsv'."
            return
        }
        try {
            $csvData = Import-Csv -LiteralPath $RutaCsv
            $columnaHost = $null
            foreach ($prop in $csvData[0].PSObject.Properties.Name) {
                if ($prop -match '^(?i)(Hostname|Name|Equipo|ComputerName|DeviceName)$') {
                    $columnaHost = $prop
                    break
                }
            }

            if (-not $columnaHost) {
                Write-Error "El archivo CSV no contiene una columna 'Hostname', 'Name' o 'Equipo'."
                return
            }

            # Detectar dinámicamente columna de fecha de Join AD (admite FechaJoinAD, Fecha Join AD, WhenCreated, FechaHora, etc.)
            $columnaFechaAD = $null
            foreach ($prop in $csvData[0].PSObject.Properties.Name) {
                if ($prop -match '^(?i)(FechaJoinAD|Fecha\s*Join\s*AD|WhenCreated|FechaCreacion|Fecha\s*Creacion|FechaHora|Fecha\s*Hora|Fecha_JoinAD)$') {
                    $columnaFechaAD = $prop
                    break
                }
            }

            $conteoFechasCargadas = 0
            foreach ($fila in $csvData) {
                $val = $fila.$columnaHost
                if (-not [string]::IsNullOrWhiteSpace($val)) {
                    $hostUpper = $val.Trim().ToUpper()
                    $listaEquiposAProcesar.Add($hostUpper)

                    # Si el CSV contiene fecha de Join AD, convertirla de forma robusta
                    if ($columnaFechaAD -and -not [string]::IsNullOrWhiteSpace($fila.$columnaFechaAD)) {
                        $parsedDate = ConvertTo-DateTimeRobust -ValorFecha $fila.$columnaFechaAD
                        if ($parsedDate) {
                            $mapaFechasAD[$hostUpper] = $parsedDate
                            $conteoFechasCargadas++
                        }
                    }
                }
            }

            $detalleFechas = if ($columnaFechaAD) { " [Columna fecha '$columnaFechaAD': $conteoFechasCargadas fechas cargadas]" } else { " [Sin columna de fecha Join AD en CSV]" }
            $origenDatosTexto = "Archivo CSV: $RutaCsv ($($listaEquiposAProcesar.Count) equipos)$detalleFechas"
        }
        catch {
            Write-Error "Error al leer el archivo CSV: $($_.Exception.Message)"
            return
        }
    }
    elseif ($ConsultarAD) {
        if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
            Write-Host "`n[ERROR] El módulo 'ActiveDirectory' no está instalado en este equipo para la opción -ConsultarAD." -ForegroundColor Red
            Write-Host "Instala RSAT: Active Directory Domain Services Tools para continuar.`n" -ForegroundColor Yellow
            return
        }

        if (-not (Get-Module -Name ActiveDirectory)) {
            try {
                if ($PSVersionTable.PSVersion.Major -ge 7) {
                    Import-Module ActiveDirectory -UseWindowsPowerShell -ErrorAction Stop
                } else {
                    Import-Module ActiveDirectory -ErrorAction Stop
                }
            } catch {
                Write-Host "`n[!] Error al cargar el módulo ActiveDirectory: $($_.Exception.Message)`n" -ForegroundColor Red
                return
            }
        }

        $infoRango = Get-DateRangeCriteria -InicioManual $FechaInicioManual -FinManual $FechaFinManual
        Write-Host "`nConsultando equipos creados en Active Directory..." -ForegroundColor Cyan
        Write-Host "Criterio de fechas: $($infoRango.Texto)" -ForegroundColor Gray

        $equiposAD = @(Get-ADComputer -Filter {
            WhenCreated -ge $infoRango.Inicio -and WhenCreated -lt $infoRango.Fin
        } -Properties Name, WhenCreated)

        foreach ($eq in $equiposAD) {
            # Filtrar VMs (A* o V*) y FileServers (FS*) tal como en Validar-EvidenciasJoinAD
            if ($eq.Name -like "A*" -or $eq.Name -like "V*" -or $eq.Name -match '^(?i)FS?\d{3}') {
                continue
            }
            $hostUpper = $eq.Name.Trim().ToUpper()
            $listaEquiposAProcesar.Add($hostUpper)
            $mapaFechasAD[$hostUpper] = $eq.WhenCreated
        }
        $origenDatosTexto = "Active Directory ($($infoRango.Texto)) -> $($listaEquiposAProcesar.Count) equipos"
    }
    elseif ($script:consultarIntuneFechas) {
        try {
            $null = Connect-GraphSession -Permisos $Scopes -Forzar:$ForzarReconexion
        }
        catch {
            return
        }

        $infoRango = Get-DateRangeCriteria -InicioManual $FechaInicioManual -FinManual $FechaFinManual
        Write-Host "`nConsultando equipos registrados directamente en Intune..." -ForegroundColor Cyan
        Write-Host "Criterio de fechas: $($infoRango.Texto)" -ForegroundColor Gray

        $strInicio = $infoRango.Inicio.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        $strFin = $infoRango.Fin.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
        $uriIntuneFechas = "https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?`$filter=enrolledDateTime ge $strInicio and enrolledDateTime lt $strFin&`$select=deviceName,enrolledDateTime"
        $respIntuneFechas = Invoke-GraphGet -Uri $uriIntuneFechas

        if ($respIntuneFechas -and $respIntuneFechas.value) {
            foreach ($dev in $respIntuneFechas.value) {
                if ($dev.deviceName -and $dev.deviceName -notlike "A*" -and $dev.deviceName -notlike "V*" -and $dev.deviceName -notmatch '^(?i)FS?\d{3}') {
                    $hostUpper = $dev.deviceName.Trim().ToUpper()
                    $listaEquiposAProcesar.Add($hostUpper)
                }
            }
        }
        $origenDatosTexto = "Intune Directo ($($infoRango.Texto)) -> $($listaEquiposAProcesar.Count) equipos"
    }

    # Descartar duplicados manteniendo orden
    $equiposUnicos = @($listaEquiposAProcesar | Select-Object -Unique)

    if ($equiposUnicos.Count -eq 0) {
        Write-Host "No se especificaron equipos para auditar.`n" -ForegroundColor Yellow
        return
    }

    # ==============================================================================
    # 6. INICIAR CONEXIÓN Y PROCESAMIENTO CON GRAPH
    # ==============================================================================
    try {
        $null = Connect-GraphSession -Permisos $Scopes -Forzar:$ForzarReconexion
    }
    catch {
        return
    }

    Write-Host "`n==============================================================================" -ForegroundColor Cyan
    Write-Host " AUDITORÍA DE EQUIPOS EN MICROSOFT GRAPH / INTUNE" -ForegroundColor Yellow
    if ($origenDatosTexto) {
        Write-Host " Origen           : $origenDatosTexto" -ForegroundColor Gray
    }
    Write-Host " Total a procesar : $($equiposUnicos.Count) equipo(s)" -ForegroundColor Gray
    Write-Host " Regla de Vigencia: Fecha Registro Nube >= Fecha Join AD (evita registros obsoletos)" -ForegroundColor Gray
    Write-Host " Regla BitLocker  : Exige 2 llaves (Unidad Sistema Operativo + Unidad Datos Fijos)" -ForegroundColor Gray
    Write-Host "==============================================================================" -ForegroundColor Cyan

    $resultados = [System.Collections.Generic.List[PSCustomObject]]::new()
    $indice = 0
    $total = $equiposUnicos.Count

    foreach ($equipo in $equiposUnicos) {
        $indice++
        Write-Progress -Activity "Consultando Microsoft Graph / Intune / BitLocker" `
                       -Status "Evaluando [$indice/$total]: $equipo" `
                       -PercentComplete (($indice / $total) * 100)

        try {
            $kUpper = $equipo.Trim().ToUpper()
            $fechaAD = if ($mapaFechasAD.ContainsKey($kUpper)) { $mapaFechasAD[$kUpper] } elseif ($mapaFechasAD.ContainsKey($equipo)) { $mapaFechasAD[$equipo] } else { $null }
            $info = Get-DeviceAndBitlockerInfo -EquipoNombre $equipo -FechaJoinAD $fechaAD
            if ($info) {
                $resultados.Add($info)
            }
        }
        catch {
            Write-Warning "Error procesando el equipo '$equipo': $($_.Exception.Message)"
        }
    }
    Write-Progress -Activity "Consultando Microsoft Graph / Intune / BitLocker" -Completed

    if ($resultados.Count -eq 0) {
        Write-Host "No se obtuvieron resultados para los equipos consultados.`n" -ForegroundColor Yellow
        return
    }

    # ==============================================================================
    # 7. TABLA DE RESULTADOS EN CONSOLA
    # ==============================================================================
    Write-Host "`n"
    # Anchos calculados:
    # Hostname(13), Tipo(6), Modelo(31), Nº Serie(10), FechaJoinAD(16), FechaRegistro(16), EstadoReg(15), EstadoBitlocker(34), UsuarioPrimario(32)
    $formatoCabecera = "{0,-13} {1,-6} {2,-31} {3,-10} {4,-16} {5,-16} {6,-15} {7,-34} {8,-32}"
    Write-Host ($formatoCabecera -f "Hostname", "Tipo", "Modelo", "Nº Serie", "Fecha Join AD", "Fecha Registro", "Estado Registro", "Estado BitLocker (2 Llaves)", "Usuario Primario (Graph)") -ForegroundColor Cyan
    Write-Host ($formatoCabecera -f "--------", "----", "------", "--------", "-------------", "--------------", "---------------", "---------------------------", "------------------------") -ForegroundColor DarkCyan

    foreach ($item in $resultados) {
        # 1. Hostname y Tipo
        Write-Host ("{0,-13} " -f $item.Hostname) -NoNewline
        Write-Host ("{0,-6} " -f $item.Tipo) -NoNewline

        # 2. Modelo
        $textoModelo = if ($item.Modelo) {
            if ($item.Modelo.Length -gt 31) { $item.Modelo.Substring(0, 28) + "..." } else { $item.Modelo }
            #if ($item.Modelo) { $item.Modelo } else { "-" }
        } else { "N/A" }
        Write-Host ("{0,-31} " -f $textoModelo) -ForegroundColor Gray -NoNewline

        # 3. Número de Serie
        $textoSerie = if ($item.NumeroSerie) {
            if ($item.NumeroSerie.Length -gt 15) { $item.NumeroSerie.Substring(0, 12) + "..." } else { $item.NumeroSerie }
        } else { "N/A" }
        Write-Host ("{0,-10} " -f $textoSerie) -ForegroundColor Gray -NoNewline

        # 4. Fecha Join AD
        $textoFechaAD = if ($item.FechaJoinAD) { $item.FechaJoinAD.ToString("yyyy-MM-dd HH:mm") } else { "-" }
        $colorFechaAD = if ($item.FechaJoinAD) { "Gray" } else { "DarkGray" }
        Write-Host ("{0,-16} " -f $textoFechaAD) -ForegroundColor $colorFechaAD -NoNewline

        # 5. Fecha Registro (Intune o Entra)
        $textoFechaReg = if ($item.FechaRegistro) { $item.FechaRegistro.ToString("yyyy-MM-dd HH:mm") } else { "-" }
        $colorFechaReg = if ($item.EsRegistroAntiguo) {
            "Red"
        }
        elseif ($item.RegistroVigente -eq $true) {
            "Green"
        }
        else {
            "Gray"
        }
        Write-Host ("{0,-16} " -f $textoFechaReg) -ForegroundColor $colorFechaReg -NoNewline

        # 6. Estado Registro (Vigente, Registro Antiguo, Sin Fecha AD, No Registrado)
        $colorReg = switch ($item.EstadoRegistro) {
            "Vigente (OK)"      { "Green" }
            "Registro Antiguo"  { "Red" }
            "Sin Fecha AD"      { "DarkYellow" }
            "No Registrado"     { "DarkRed" }
            default             { "Yellow" }
        }
        Write-Host ("{0,-15} " -f $item.EstadoRegistro) -ForegroundColor $colorReg -NoNewline

        # 7. Estado BitLocker con color
        $colorBitlocker = if ($item.EsRegistroAntiguo) {
            "Yellow"
        }
        else {
            switch -Wildcard ($item.EstadoBitlocker) {
                "Completo*"     { "Green" }
                "Incompleto*"   { "Yellow" }
                "Sin Llaves*"   { "Red" }
                "No Encontrado*"{ "DarkRed" }
                default         { "Red" }
            }
        }
        Write-Host ("{0,-34} " -f $item.EstadoBitlocker) -ForegroundColor $colorBitlocker -NoNewline

        # 8. Usuario Primario (Graph) - Sin truncar nombre
        $usrTexto = if ($item.UsuarioPrimario) { $item.UsuarioPrimario } else { "-" }
        $colorUsr = if ($item.UsuarioPrimario -and $item.UsuarioPrimario -ne "No asignado") { "White" } else { "DarkGray" }
        Write-Host ("{0,-32}" -f $usrTexto) -ForegroundColor $colorUsr
    }

    # ==============================================================================
    # 8. RESUMEN Y TOTALES
    # ==============================================================================
    Write-Host "`n==============================================================================" -ForegroundColor DarkCyan
    $totEquipos = $resultados.Count
    $vigentes = @($resultados | Where-Object { $_.RegistroVigente -eq $true }).Count
    $antiguos = @($resultados | Where-Object { $_.EsRegistroAntiguo }).Count
    $sinFechaAD = @($resultados | Where-Object { -not $_.FechaJoinAD -and $_.RegistradoEnIntune -like "Sí*" }).Count
    $enroladosIntune = @($resultados | Where-Object { $_.RegistradoEnIntune -like "Sí*" }).Count
    $equiposConDuplicados = @($resultados | Where-Object { $_.TieneDuplicadosIntune -or $_.TieneDuplicadosEntra }).Count

    $completosVigentes = @($resultados | Where-Object { $_.TieneLlaveSO -eq "Sí" -and $_.TieneLlaveDatos -eq "Sí" -and -not $_.EsRegistroAntiguo }).Count
    $completosAntiguos = @($resultados | Where-Object { $_.TieneLlaveSO -eq "Sí" -and $_.TieneLlaveDatos -eq "Sí" -and $_.EsRegistroAntiguo }).Count
    $soloSO = @($resultados | Where-Object { $_.TieneLlaveSO -eq "Sí" -and $_.TieneLlaveDatos -ne "Sí" }).Count
    $soloDatos = @($resultados | Where-Object { $_.TieneLlaveSO -ne "Sí" -and $_.TieneLlaveDatos -eq "Sí" }).Count
    $sinLlaves = @($resultados | Where-Object { $_.TieneLlaveSO -ne "Sí" -and $_.TieneLlaveDatos -ne "Sí" -and $_.EstadoBitlocker -ne "No Encontrado" }).Count
    $noEncontrados = @($resultados | Where-Object { $_.EstadoBitlocker -eq "No Encontrado" }).Count

    Write-Host " RESUMEN DE VALIDACIÓN EN MICROSOFT GRAPH / INTUNE" -ForegroundColor Yellow
    Write-Host " Total Equipos Auditados          : $totEquipos" -ForegroundColor Cyan
    Write-Host " Enrolados en Intune              : $enroladosIntune de $totEquipos" -ForegroundColor Cyan
    Write-Host "  -> Registros Vigentes (Fecha OK): $vigentes" -ForegroundColor Green
    if ($antiguos -gt 0) {
        Write-Host "  -> Registros Antiguos/Obsoletos : $antiguos (Registro previo al Join AD)" -ForegroundColor Red
    }
    if ($sinFechaAD -gt 0) {
        Write-Host "  -> Sin Fecha AD (Sin comparar)  : $sinFechaAD" -ForegroundColor DarkYellow
    }
    if ($equiposConDuplicados -gt 0) {
        Write-Host "  -> Equipos con Duplicados Intune: $equiposConDuplicados (Alerta de múltiples registros)" -ForegroundColor Red
    }
    Write-Host " Estado BitLocker (2 Llaves):" -ForegroundColor Cyan
    Write-Host "  -> Cumplen 2 Llaves y Vigente   : $completosVigentes" -ForegroundColor Green
    if ($completosAntiguos -gt 0) {
        Write-Host "  -> Cumplen 2 Llaves pero Antiguo: $completosAntiguos (Llaves previas al Join AD)" -ForegroundColor Yellow
    }
    Write-Host "  -> Faltan Llaves (Solo SO)      : $soloSO" -ForegroundColor Yellow
    Write-Host "  -> Faltan Llaves (Solo Datos)   : $soloDatos" -ForegroundColor Yellow
    Write-Host "  -> Sin Ninguna Llave en Nube    : $sinLlaves" -ForegroundColor Red
    if ($noEncontrados -gt 0) {
        Write-Host "  -> No Encontrados en Graph      : $noEncontrados" -ForegroundColor DarkRed
    }
    Write-Host "==============================================================================" -ForegroundColor DarkCyan

    # Detalle de equipos con registros duplicados en Intune / Entra ID
    $duplicadosLista = @($resultados | Where-Object { $_.TieneDuplicadosIntune -or $_.TieneDuplicadosEntra })
    if ($duplicadosLista.Count -gt 0) {
        Write-Host "`n[!] ALERTA - EQUIPOS CON REGISTROS DUPLICADOS EN LA NUBE ($($duplicadosLista.Count)):" -ForegroundColor Red
        Write-Host "    (Existe más de 1 registro en Intune/Entra para el mismo hostname. Se muestra la info del más reciente)" -ForegroundColor Yellow
        foreach ($dup in $duplicadosLista) {
            $fReg = if ($dup.FechaRegistro) { $dup.FechaRegistro.ToString("yyyy-MM-dd HH:mm") } else { "-" }
            $cantReg = if ($dup.TieneDuplicadosIntune) { "$($dup.TotalRegistrosIntune) en Intune" } else { "$($dup.TotalRegistrosEntra) en Entra ID" }
            Write-Host "  - Hostname: " -ForegroundColor Gray -NoNewline
            Write-Host ("{0,-13}" -f $dup.Hostname) -ForegroundColor Red -NoNewline
            Write-Host " | Cantidad: " -ForegroundColor Gray -NoNewline
            Write-Host ("{0,-14}" -f $cantReg) -ForegroundColor Yellow -NoNewline
            Write-Host " | Registro Más Reciente: " -ForegroundColor Gray -NoNewline
            Write-Host ("{0,-16}" -f $fReg) -ForegroundColor Cyan -NoNewline
            Write-Host " | Usuario: $($dup.UsuarioPrimario)" -ForegroundColor White
        }
        Write-Host "`n==============================================================================" -ForegroundColor DarkCyan
    }

    # Detalle de equipos con registro antiguo u obsoleto
    if ($antiguos -gt 0) {
        Write-Host "`n[!] ALERTA - EQUIPOS CON REGISTRO ANTIGUO U OBSOLETO EN INTUNE ($antiguos):" -ForegroundColor Red
        Write-Host "    (El registro en Intune/Entra es anterior a la fecha de subida al Active Directory)" -ForegroundColor Yellow
        foreach ($ant in ($resultados | Where-Object { $_.EsRegistroAntiguo })) {
            $fAD = if ($ant.FechaJoinAD) { $ant.FechaJoinAD.ToString("yyyy-MM-dd HH:mm") } else { "-" }
            $fInt = if ($ant.FechaRegistro) { $ant.FechaRegistro.ToString("yyyy-MM-dd HH:mm") } else { "-" }
            Write-Host "  - Hostname: " -ForegroundColor Gray -NoNewline
            Write-Host ("{0,-13}" -f $ant.Hostname) -ForegroundColor Red -NoNewline
            Write-Host " | Join AD: " -ForegroundColor Gray -NoNewline
            Write-Host ("{0,-16}" -f $fAD) -ForegroundColor Cyan -NoNewline
            Write-Host " | Registro Intune: " -ForegroundColor Gray -NoNewline
            Write-Host ("{0,-16}" -f $fInt) -ForegroundColor Red -NoNewline
            Write-Host " | Usuario: $($ant.UsuarioPrimario)" -ForegroundColor White
        }
        Write-Host "`n==============================================================================" -ForegroundColor DarkCyan
    }

    # Detalle de equipos con incumplimiento de llaves BitLocker
    $equiposConFalla = @($resultados | Where-Object { -not ($_.TieneLlaveSO -eq "Sí" -and $_.TieneLlaveDatos -eq "Sí" -and -not $_.EsRegistroAntiguo) })
    if ($equiposConFalla.Count -gt 0) {
        Write-Host "`n[!] ALERTA - EQUIPOS CON LLAVES DE BITLOCKER FALTANTES U OBSOLETAS ($($equiposConFalla.Count)):`n" -ForegroundColor Yellow
        foreach ($f in $equiposConFalla) {
            Write-Host "  - Hostname: " -ForegroundColor Gray -NoNewline
            Write-Host ("{0,-13}" -f $f.Hostname) -ForegroundColor Red -NoNewline
            Write-Host " | Estado: " -ForegroundColor Gray -NoNewline
            Write-Host ("{0,-32}" -f $f.EstadoBitlocker) -ForegroundColor Yellow -NoNewline
            Write-Host " | Registro: $($f.EstadoRegistro)" -ForegroundColor Cyan
        }
        Write-Host "`n==============================================================================" -ForegroundColor DarkCyan
    }

    # ==============================================================================
    # 9. EXPORTACIÓN A CSV
    # ==============================================================================
    if ($ExportarCsv) {
        try {
            $dirCsv = Split-Path -Path $ExportarCsv -Parent
            if ($dirCsv -and -not (Test-Path -LiteralPath $dirCsv -PathType Container)) {
                New-Item -Path $dirCsv -ItemType Directory -Force | Out-Null
            }

            $resultados | Select-Object Hostname, Tipo, Modelo, Fabricante, NumeroSerie, FechaJoinAD, FechaRegistro, EstadoRegistro, RegistroVigente,
                                        EsRegistroAntiguo, TotalRegistrosIntune, TieneDuplicadosIntune, EstadoBitlocker, TieneLlaveSO, TieneLlaveDatos,
                                        TotalLlavesBitlocker, FechaLlaveSO, FechaLlaveDatos, IdLlaveSO, IdLlaveDatos,
                                        UsuarioPrimario, UpnUsuarioPrimario, FechaRegistroIntune, FechaRegistroEntra,
                                        RegistradoEnIntune, EstadoCumplimiento, AzureADDeviceId, IntuneDeviceId, Observaciones |
            Export-Csv -Path $ExportarCsv -NoTypeInformation -Encoding UTF8

            Write-Host "Reporte de Graph/Intune exportado exitosamente en: $ExportarCsv" -ForegroundColor Green
        }
        catch {
            Write-Warning "No se pudo exportar el CSV en '$ExportarCsv': $($_.Exception.Message)"
        }
    }
}
