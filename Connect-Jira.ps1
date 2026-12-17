<#
* ==============================================================================
* CAMPOS PERSONALIZADOS (CUSTOM FIELDS) DE JIRA:
*   customfield_11298 = "Nombre del Usuario Afectado"
*   customfield_11300 = "Usuario Solicitante"
*   customfield_11275 = "Nº Anexo y/o Celular"
*   customfield_34404 = "Nombre de Equipo"
*   customfield_11299 = "Encargado de la Atención"
*   customfield_13701 = "<Categoria Cierre - Incidencias>"
*   customfield_13700 = "<Categoria Cierre - Requerimientos>"
*   customfield_34049 = "Equipo asignado a"
* ==============================================================================
#>

[CmdletBinding()]
param (
    [switch]$Encuestas,
    [switch]$ActualizarPassword,
    [string]$Fecha,
    [string]$FechaDesde,
    [string]$FechaHasta,
    [string]$Analista = "EM72647765",
    [string]$BaseUrl = "https://mesadeayuda.domibco.com.pe:8443",
    [string]$PswdFile = "C:\Users\em72647765\Documents\EM72647765"
)

# * ==============================================================================
# * INICIALIZACIÓN DE VARIABLE GLOBAL DE SESIÓN
# * ==============================================================================
if (-not (Get-Variable jiraSession -Scope Global -ErrorAction SilentlyContinue)) {
    $global:jiraSession = $null
}

# * ==============================================================================
# * 1. FUNCIONES NÚCLEO DE SESIÓN E INFRAESTRUCTURA
# * ==============================================================================

function Connect-Jira {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Usuario,

        [Parameter(Mandatory = $true)]
        [System.Security.SecureString]$Password
    )

    $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession

    $BSTR = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password)
    try {
        $plainPass = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($BSTR)
        $body = @{ username = $Usuario; password = $plainPass } | ConvertTo-Json
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($BSTR)
        Remove-Variable plainPass -ErrorAction SilentlyContinue
    }

    $null = Invoke-RestMethod `
        -Uri "$BaseUrl/rest/auth/1/session" `
        -Method Post `
        -ContentType "application/json" `
        -Body $body `
        -WebSession $session

    return $session
}

function Test-JiraSession {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false)]
        $Session = $global:jiraSession
    )

    if ($null -eq $Session) {
        return $false
    }

    try {
        Invoke-RestMethod `
            -Uri "$BaseUrl/rest/api/2/myself" `
            -Method Get `
            -WebSession $Session `
            -ErrorAction Stop | Out-Null

        return $true
    } catch {
        return $false
    }
}

function Get-JiraSession {
    [CmdletBinding()]
    param ()

    # * 1. Validar si ya existe una sesión activa y funcional
    if (Test-JiraSession -Session $global:jiraSession) {
        return $global:jiraSession
    }

    # * 2. Si se identifica que está desconectado, desencadenar la conexión automáticamente
    Write-Host "`n[i] Sesión de Jira no iniciada o expirada. Conectando..." -ForegroundColor Yellow

    # ! Validar disponibilidad del archivo de credencial
    if (-not (Test-Path -Path $PswdFile)) {
        Write-Host "[!] Archivo de credencial no encontrado en: $PswdFile" -ForegroundColor Red
        return $null
    }

    try {
        # * Leer y limpiar el contenido de la credencial (ignorar saltos de línea que rompan ConvertTo-SecureString)
        $rawPswd = (Get-Content -Path $PswdFile | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1).Trim()
        $SecurePswd = ConvertTo-SecureString -String $rawPswd

        $nuevaSesion = Connect-Jira -Usuario $Analista -Password $SecurePswd

        if (Test-JiraSession -Session $nuevaSesion) {
            $global:jiraSession = $nuevaSesion
            Write-Host "[OK] Conexión exitosa a Jira ($Analista)." -ForegroundColor Green
            return $global:jiraSession
        } else {
            $global:jiraSession = $null
            Write-Host "[!] No se pudo validar la sesión tras conectar a Jira." -ForegroundColor Red
            return $null
        }
    } catch {
        $global:jiraSession = $null
        Write-Host "[!] Error al autenticar en Jira: $($_.Exception.Message)" -ForegroundColor Red
        return $null
    }
}

function Disconnect-Jira {
    [CmdletBinding()]
    param ()

    if ($global:jiraSession) {
        try {
            Invoke-RestMethod `
                -Uri "$BaseUrl/rest/auth/1/session" `
                -Method Delete `
                -WebSession $global:jiraSession `
                -ErrorAction SilentlyContinue | Out-Null
        } catch {
            # Silencioso en caso de error al invalidar cookie
        }

        $global:jiraSession = $null
        Write-Host "`n[OK] Sesión de Jira cerrada correctamente." -ForegroundColor Green
    } else {
        Write-Host "`n[i] No había ninguna sesión activa para cerrar." -ForegroundColor Yellow
    }
}

function Set-JiraPassword {
    [CmdletBinding()]
    param ()

    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "               ACTUALIZAR CONTRASEÑA ENCRIPTADA DE JIRA               " -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "Usuario destino : $Analista" -ForegroundColor Cyan
    Write-Host "Ruta de archivo : $PswdFile" -ForegroundColor Cyan
    Write-Host ""

    # * Solicitar la contraseña de forma enmascarada
    $securePass = Read-Host "Ingresa la nueva contraseña para '$Analista'" -AsSecureString
    if (-not $securePass -or $securePass.Length -eq 0) {
        Write-Host "[!] No se ingresó ninguna contraseña. Operación cancelada." -ForegroundColor Yellow
        return
    }

    try {
        # * Asegurar la existencia del directorio contenedor
        $parentDir = Split-Path -Path $PswdFile -Parent
        if ($parentDir -and -not (Test-Path -Path $parentDir)) {
            $null = New-Item -ItemType Directory -Path $parentDir -Force
        }

        # * Convertir a cadena encriptada DPAPI y guardar en archivo
        $encryptedPass = $securePass | ConvertFrom-SecureString
        $encryptedPass | Set-Content -Path $PswdFile -Force

        Write-Host "`n[OK] Contraseña encriptada y guardada exitosamente en:" -ForegroundColor Green
        Write-Host "     $PswdFile" -ForegroundColor Gray

        # * Invalidar sesión previa para exigir reconexión con la nueva clave
        $global:jiraSession = $null

        # * Probar inmediatamente la nueva contraseña para validar validez
        Write-Host "`n[?] Validando la nueva contraseña contra Jira..." -ForegroundColor Cyan
        $testSession = Connect-Jira -Usuario $Analista -Password $securePass
        if (Test-JiraSession -Session $testSession) {
            $global:jiraSession = $testSession
            Write-Host "[OK] Verificación exitosa: La nueva contraseña funciona correctamente en Jira." -ForegroundColor Green
        } else {
            Write-Host "[!] Advertencia: La contraseña se guardó, pero falló la autenticación en Jira. Verifica tus credenciales." -ForegroundColor Yellow
        }
    } catch {
        Write-Host "[!] Error al guardar la contraseña: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Resolve-JiraSession {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false)]
        $Session
    )

    if ($Session) {
        return $Session
    }

    $activeSession = Get-JiraSession
    if (-not $activeSession) {
        throw "No se pudo conectar a Jira."
    }

    return $activeSession
}

function Invoke-JiraApi {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Endpoint,

        [Parameter(Mandatory = $false)]
        [ValidateSet("Get", "Post", "Put", "Delete")]
        [string]$Method = "Get",

        [Parameter(Mandatory = $false)]
        [object]$Body,

        [Parameter(Mandatory = $false)]
        [int]$JsonDepth = 10,

        [Parameter(Mandatory = $false)]
        $Session
    )

    $activeSession = Resolve-JiraSession -Session $Session

    $uri = if ($Endpoint -match '^https?://') {
        $Endpoint
    } else {
        "$($BaseUrl.TrimEnd('/'))/$($Endpoint.TrimStart('/'))"
    }

    $params = @{
        Uri         = $uri
        Method      = $Method
        WebSession  = $activeSession
        ErrorAction = "Stop"
    }

    if ($PSBoundParameters.ContainsKey("Body") -and $null -ne $Body) {
        $jsonBody = if ($Body -is [string]) {
            $Body
        } else {
            $Body | ConvertTo-Json -Depth $JsonDepth
        }

        # Enviar siempre en UTF-8 para preservar tildes y caracteres especiales en JQL/campos
        $params.ContentType = "application/json; charset=utf-8"
        $params.Body        = [System.Text.Encoding]::UTF8.GetBytes($jsonBody)
    }

    return Invoke-RestMethod @params
}

function Invoke-JiraJqlSearch {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Jql,

        [Parameter(Mandatory = $false)]
        [string[]]$Fields,

        [Parameter(Mandatory = $false)]
        [string[]]$Expand,

        [Parameter(Mandatory = $false)]
        [int]$PageSize = 100,

        [Parameter(Mandatory = $false)]
        [int]$MaxItems = 0,

        [Parameter(Mandatory = $false)]
        $Session
    )

    $activeSession = Resolve-JiraSession -Session $Session
    $issues = [System.Collections.Generic.List[object]]::new()
    $startAt = 0

    do {
        $limitePagina = if ($MaxItems -gt 0) {
            [math]::Min($PageSize, $MaxItems - $issues.Count)
        } else {
            $PageSize
        }

        if ($limitePagina -le 0) {
            break
        }

        $body = @{
            jql        = $Jql
            startAt    = $startAt
            maxResults = $limitePagina
        }

        if ($Fields -and $Fields.Count -gt 0) {
            $body.fields = $Fields
        }

        if ($Expand -and $Expand.Count -gt 0) {
            $body.expand = $Expand
        }

        $respuesta = Invoke-JiraApi `
            -Endpoint "/rest/api/2/search" `
            -Method Post `
            -Body $body `
            -Session $activeSession

        $pagina = @($respuesta.issues | Where-Object { $null -ne $_ })
        foreach ($issue in $pagina) {
            $issues.Add($issue)
        }

        $startAt += $pagina.Count
        $total = if ($null -ne $respuesta.total) { [int]$respuesta.total } else { $startAt }

    } while (
        $pagina.Count -gt 0 -and
        $startAt -lt $total -and
        ($MaxItems -le 0 -or $issues.Count -lt $MaxItems)
    )

    return $issues.ToArray()
}

function Invoke-JiraPaginatedGet {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Endpoint,

        [Parameter(Mandatory = $true)]
        [string]$ItemsProperty,

        [Parameter(Mandatory = $false)]
        [int]$PageSize = 100,

        [Parameter(Mandatory = $false)]
        [int]$MaxItems = 0,

        [Parameter(Mandatory = $false)]
        $Session
    )

    $activeSession = Resolve-JiraSession -Session $Session
    $resultados = [System.Collections.Generic.List[object]]::new()
    $startAt = 0
    $separador = if ($Endpoint -match '\?') { '&' } else { '?' }

    do {
        $limitePagina = if ($MaxItems -gt 0) {
            [math]::Min($PageSize, $MaxItems - $resultados.Count)
        } else {
            $PageSize
        }

        if ($limitePagina -le 0) {
            break
        }

        $endpointPagina = "${Endpoint}${separador}startAt=$startAt&maxResults=$limitePagina"
        $respuesta = Invoke-JiraApi -Endpoint $endpointPagina -Method Get -Session $activeSession

        $pagina = @($respuesta.$ItemsProperty | Where-Object { $null -ne $_ })
        foreach ($item in $pagina) {
            $resultados.Add($item)
        }

        $startAt += $pagina.Count
        $total = if ($null -ne $respuesta.total) { [int]$respuesta.total } else { $startAt }

    } while (
        $pagina.Count -gt 0 -and
        $startAt -lt $total -and
        ($MaxItems -le 0 -or $resultados.Count -lt $MaxItems)
    )

    return $resultados.ToArray()
}

# * ==============================================================================
# * 2. FUNCIONES DE APOYO Y UTILIDADES
# * ==============================================================================

function ConvertTo-JiraDate {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$TextoFecha
    )

    $texto = $TextoFecha.Trim()
    $formatos = @(
        "dd/MM/yyyy", "d/M/yyyy", "dd-MM-yyyy", "d-M-yyyy",
        "yyyy-MM-dd", "yyyy/MM/dd", "yyyy.MM.dd"
    )
    $culture = [System.Globalization.CultureInfo]::InvariantCulture

    foreach ($fmt in $formatos) {
        try {
            return [DateTime]::ParseExact($texto, $fmt, $culture)
        } catch {
            # Continuar con el siguiente formato si no coincide
        }
    }

    try {
        return [DateTime]::Parse($texto)
    } catch {
        return $null
    }
}

function Get-JiraCategoriaCierre {

    param(
        [object]$Campo
    )

    if ($null -eq $Campo) {
        return "[SIN CATEGORIA]"
    }

    # Convertir JSON si viene como texto
    if ($Campo -is [string]) {

        if ([string]::IsNullOrWhiteSpace($Campo)) {
            return "[SIN CATEGORIA]"
        }

        try {
            $Campo = $Campo | ConvertFrom-Json -ErrorAction Stop
        }
        catch {
            return $Campo
        }
    }

    $Partes = [System.Collections.Generic.List[string]]::new()

    # Obtener categoria principal
    if ($Campo.value) {

        $Partes.Add([string]$Campo.value)

    }
    elseif ($Campo.name) {

        $Partes.Add([string]$Campo.name)

    }

    # Obtener subcategoria
    if ($Campo.child) {

        if ($Campo.child.value) {

            $Partes.Add([string]$Campo.child.value)

        }
        elseif ($Campo.child.name) {

            $Partes.Add([string]$Campo.child.name)

        }

    }

    # Alternativa para JSON con propiedad subcategory
    if ($Campo.subcategory) {

        if ($Campo.subcategory -is [string]) {

            $Partes.Add($Campo.subcategory)

        }
        elseif ($Campo.subcategory.value) {

            $Partes.Add([string]$Campo.subcategory.value)

        }

    }

    if ($Partes.Count -eq 0) {
        return "[SIN CATEGORIA]"
    }

    return ($Partes -join " - ")

}

# * ==============================================================================
# * 3. FUNCIONES DE EJECUCIÓN (OPERATIVAS)
# * ==============================================================================

function Get-JiraTicketCustomFields {
    [CmdletBinding()]
    param (
        [string]$Ticket = "SIS-2012351"
    )

    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host " CONSULTAR CUSTOM FIELDS DEL TICKET $Ticket" -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan

    try {
        # 1. Obtener todos los campos del ticket
        $resultado = Invoke-JiraApi -Endpoint "/rest/api/2/issue/$($Ticket)?fields=*all&expand=names"

        Write-Host "`n[OK] Ticket encontrado: $($resultado.key)" -ForegroundColor Green

        # 3. Recorrer todos los campos personalizados
        $lista = foreach ($propiedad in $resultado.fields.PSObject.Properties) {

            $idCampo = $propiedad.Name

            if ($idCampo -like "customfield_*") {

                $nombreCampo = $resultado.names.$idCampo
                $valorCampo = $propiedad.Value

                # Convertir valores complejos a JSON
                if ($null -eq $valorCampo) {
                    $valorTexto = "[VACIO]"
                }
                elseif ($valorCampo -is [string]) {
                    $valorTexto = $valorCampo
                }
                else {
                    $valorTexto = $valorCampo |
                        ConvertTo-Json -Depth 15 -Compress
                }

                [PSCustomObject]@{
                    CustomField = $idCampo
                    Nombre      = $nombreCampo
                    Valor       = $valorTexto
                }
            }
        }

        # 4. Mostrar todos los campos
        Write-Host ""
        Write-Host "======================================================================" -ForegroundColor Cyan
        Write-Host " LISTADO DE CUSTOM FIELDS " -ForegroundColor Yellow
        Write-Host "======================================================================" -ForegroundColor Cyan

        $lista |
            Sort-Object CustomField |
            Format-List CustomField, Nombre, Valor

        # 5. Solicitar filtros mediante Read-Host
        Write-Host ""
        Write-Host "======================================================================" -ForegroundColor Cyan
        Write-Host " BUSQUEDA PERSONALIZADA DE CUSTOM FIELDS " -ForegroundColor Yellow
        Write-Host "======================================================================" -ForegroundColor Cyan

        Write-Host ""
        Write-Host "Deja el campo vacio para omitir ese filtro." -ForegroundColor DarkGray

        $buscarNombre = Read-Host "Ingrese el NOMBRE del campo a buscar"
        $buscarValor  = Read-Host "Ingrese el VALOR del campo a buscar"

        # 6. Aplicar filtros dinamicos
        $campoEncontrado = @($lista | Where-Object {

            $coincideNombre = $true
            $coincideValor  = $true

            # Filtrar por Nombre
            if (-not [string]::IsNullOrWhiteSpace($buscarNombre)) {
                $coincideNombre = $_.Nombre -like "*$buscarNombre*"
            }

            # Filtrar por Valor
            if (-not [string]::IsNullOrWhiteSpace($buscarValor)) {
                $coincideValor = $_.Valor -like "*$buscarValor*"
            }

            $coincideNombre -and $coincideValor
        })

        # 7. Mostrar resultados
        Write-Host ""
        Write-Host "======================================================================" -ForegroundColor Cyan
        Write-Host " RESULTADOS DE LA BUSQUEDA " -ForegroundColor Yellow
        Write-Host "======================================================================" -ForegroundColor Cyan

        if ($campoEncontrado.Count -gt 0) {

            $campoEncontrado |
                Format-List CustomField, Nombre, Valor

            Write-Host "[OK] Se encontraron $($campoEncontrado.Count) campos." -ForegroundColor Green

        }
        else {
            Write-Host "[!] No se encontraron campos con los filtros ingresados." -ForegroundColor Yellow
        }

        return
    }
    catch {
        Write-Host "[!] Error consultando Jira: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Get-JiraGDSAbiertos {
    [CmdletBinding()]
    param ()

    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host " TICKETS GDS ABIERTOS INFORMADOS POR MI" -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan

    # 1. Consulta JQL
    $jql = @"
project = GDS
AND status not in (Resuelto, Cancelado, Entregado)
AND reporter in (currentUser())
ORDER BY updated DESC, created DESC
"@

    # 2. Campos necesarios
    $campos = @(
        "summary",
        "status",
        "reporter",
        "customfield_34049",
        "created",
        "issuelinks"
    )

    $lista = @()

    try {

        Write-Host "`n[i] Consultando tickets GDS..." -ForegroundColor Cyan

        # 3. Consultar todas las paginas
        $issues = @(Invoke-JiraJqlSearch -Jql $jql -Fields $campos)

        foreach ($issue in $issues) {

                $f = $issue.fields

                # ========================================
                # TICKET GDS
                # ========================================

                $ticket = $issue.key

                # ========================================
                # RESUMEN
                # ========================================

                $resumen = $f.summary

                # ========================================
                # ESTADO
                # ========================================

                $estado = $f.status.name

                # ========================================
                # USUARIO INFORMADOR
                # ========================================

                $informador = "Sin informador"

                if ($f.reporter) {

                    if ($f.reporter.displayName) {
                        $informador = $f.reporter.displayName
                    }
                    elseif ($f.reporter.name) {
                        $informador = $f.reporter.name
                    }

                }

                # ========================================
                # EQUIPO ASIGNADO A
                # customfield_34049
                # ========================================

                $equipo = "Sin equipo asignado"

                $equipoRaw = $f.customfield_34049

                if ($null -ne $equipoRaw) {

                    if ($equipoRaw.displayName) {
                        $equipo = $equipoRaw.displayName
                    }
                    elseif ($equipoRaw.name) {
                        $equipo = $equipoRaw.name
                    }
                    elseif ($equipoRaw.value) {
                        $equipo = $equipoRaw.value
                    }
                    elseif ($equipoRaw -is [string]) {
                        $equipo = $equipoRaw
                    }

                }

                # ========================================
                # FECHA DE CREACION
                # ========================================

                $fechaCreacion = ""

                if ($f.created) {

                    $fechaCreacion = (
                        [datetime]$f.created
                    ).ToString("dd/MM/yyyy HH:mm")

                }

                # ========================================
                # TICKETS ENLAZADOS
                # ========================================

                $ticketsEnlazados = @()

                if ($f.issuelinks) {

                    foreach ($link in $f.issuelinks) {

                        if ($link.outwardIssue) {

                            $ticketsEnlazados +=
                                $link.outwardIssue.key

                        }

                        if ($link.inwardIssue) {

                            $ticketsEnlazados +=
                                $link.inwardIssue.key

                        }

                    }

                }

                $ticketsEnlazados = @(
                    $ticketsEnlazados |
                    Sort-Object -Unique
                )

                if ($ticketsEnlazados.Count -gt 0) {

                    $enlazados = $ticketsEnlazados -join ", "

                }
                else {

                    $enlazados = "Sin tickets enlazados"

                }

                # ========================================
                # CREAR OBJETO RESULTADO
                # ========================================

                $lista += [PSCustomObject]@{

                    Ticket        = $ticket
                    Resumen       = $resumen
                    Estado        = $estado
                    Enlazados     = $enlazados
                    Informador    = $informador
                    Equipo        = $equipo
                    FechaCreacion = $fechaCreacion

                }

            }

        # ========================================
        # VALIDAR RESULTADOS
        # ========================================

        if ($lista.Count -eq 0) {

            Write-Host ""
            Write-Host "[i] No tienes tickets GDS pendientes." -ForegroundColor Yellow

            return
        }

        # ========================================
        # MOSTRAR RESULTADOS
        # ========================================

        Write-Host ""
        Write-Host "======================================================================" -ForegroundColor Cyan
        Write-Host " RESULTADOS DE TICKETS GDS" -ForegroundColor Yellow
        Write-Host "======================================================================" -ForegroundColor Cyan

        foreach ($item in $lista) {

            Write-Host ""
            Write-Host "----------------------------------------------------------------------" -ForegroundColor DarkGray

            Write-Host "Ticket GDS     : " -NoNewline
            Write-Host $item.Ticket -ForegroundColor Yellow

            Write-Host "Resumen        : $($item.Resumen)"

            Write-Host "Estado         : " -NoNewline
            Write-Host $item.Estado -ForegroundColor Cyan

            Write-Host "Enlazados      : " -NoNewline
            Write-Host $item.Enlazados -ForegroundColor Green

            Write-Host "Informador     : $($item.Informador)"

            Write-Host "Equipo asignado: " -NoNewline
            Write-Host $item.Equipo -ForegroundColor Magenta

            Write-Host "Fecha creacion : $($item.FechaCreacion)"

        }

        Write-Host ""
        Write-Host "======================================================================" -ForegroundColor Cyan

        Write-Host "[OK] Total de tickets GDS: $($lista.Count)" -ForegroundColor Green

        Write-Host "======================================================================" -ForegroundColor Cyan

        return

    }
    catch {

        Write-Host ""
        Write-Host "[!] Error consultando Jira:" -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red

    }
}

function Invoke-GeneradorEncuestas {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [string]$FiltroFechaJQL,

        [Parameter(Mandatory = $false)]
        [string]$DescripcionPeriodo = "hoy"
    )

    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "                GENERADOR DE ENCUESTAS DE SATISFACCIÓN                " -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan

    # * 1. Construir la consulta JQL con el filtro de fecha especificado
    $jql = @"
project = SIS
AND issuetype in ("Incidencias - Sistemas", "Requerimientos - Sistemas")
AND status = Resuelto
AND $FiltroFechaJQL
AND cf[11299] = $Analista
ORDER BY resolved DESC
"@

    $campos = @(
        "summary",
        "customfield_11298",
        "customfield_11300"
    )

    Write-Host "`n[i] Consultando tickets resueltos ($DescripcionPeriodo) para el analista '$Analista'..." -ForegroundColor Cyan

    try {
        $issues = @(Invoke-JiraJqlSearch -Jql $jql -Fields $campos)

        if ($issues.Count -eq 0) {
            Write-Host "`n[i] No se encontraron incidencias o requerimientos resueltos en $DescripcionPeriodo." -ForegroundColor Yellow
            return
        }

        Write-Host "[OK] Se encontraron $($issues.Count) ticket(s) resuelto(s).`n" -ForegroundColor Green

        foreach ($issue in $issues) {
            $ticket = $issue.key
            $titulo = $issue.fields.summary
            $afectado = $issue.fields.customfield_11298
            $solicitante = $issue.fields.customfield_11300

            # * Obtener correo y nombre del usuario (prioridad: afectado -> solicitante)
            $correo = $null

            if ($afectado -and $afectado.emailAddress) {
                $correo = $afectado.emailAddress
            } elseif ($solicitante -and $solicitante.emailAddress) {
                $correo = $solicitante.emailAddress
            }

            # * Mostrar ficha y plantilla de mensaje para el usuario
            Write-Host ("{0}" -f $(if ($correo) { $correo } else { "[Sin correo registrado]" })) -ForegroundColor DarkCyan
            Write-Host ""
            Write-Host "════════════════════════════════════════════════════════════════════" -ForegroundColor Cyan
            Write-Host ""
            Write-Host @"
Hola @ 👋,
¡Un gusto saludarte! Tu solicitud ha sido resuelta.
Para ayudarnos a mejorar, te invitamos a completar una breve encuesta de satisfacción. Solo te tomará un minuto y tu opinión es muy valiosa para nosotros.

Detalles de la incidencia:
🆔 Ticket: *$ticket*
📝 Caso: *$titulo*

👉 Accede a la encuesta aquí:
🔗 https://forms.office.com/r/5yMRA4rVEf Encuesta de satisfacción: Soporte N2 Micro

¡Gracias por tu tiempo! Que tengas un excelente día. 🚀
"@
            Write-Host ""
            Write-Host "════════════════════════════════════════════════════════════════════" -ForegroundColor Cyan
            Write-Host ""
        }

        Write-Host "[FIN] Total de casos procesados: $($issues.Count)" -ForegroundColor Green

    } catch {
        Write-Host "[!] Error al consultar Jira: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Invoke-EncuestaSatisfaccion {
    [CmdletBinding()]
    param ()

    # * Ejecución rápida para las incidencias resueltas en el día de hoy
    Invoke-GeneradorEncuestas `
        -FiltroFechaJQL "resolved >= startOfDay() AND resolved <= now()" `
        -DescripcionPeriodo "el día de hoy"
}

function Invoke-EncuestaSatisfaccionRango {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false)]
        [string]$Desde,

        [Parameter(Mandatory = $false)]
        [string]$Hasta
    )

    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "          ENCUESTAS POR FECHA ESPECÍFICA O RANGO DE DÍAS              " -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan

    # * Si no se recibieron por parámetros, solicitar interactivamente
    if (-not $Desde) {
        Write-Host "Formatos aceptados: DD/MM/AAAA (ej: 23/10/2026) o AAAA-MM-DD" -ForegroundColor Gray
        $Desde = Read-Host "`nIngresa la fecha de inicio o día específico"
    }

    if ([string]::IsNullOrWhiteSpace($Desde)) {
        Write-Host "[!] Fecha de inicio no proporcionada. Operación cancelada." -ForegroundColor Red
        return
    }

    # * Parsear fecha inicial
    $dtDesde = ConvertTo-JiraDate -TextoFecha $Desde
    if (-not $dtDesde) {
        Write-Host "[!] El formato de la fecha '$Desde' no es válido." -ForegroundColor Red
        return
    }

    if (-not $Hasta) {
        $Hasta = Read-Host "Ingresa la fecha fin (Presiona Enter para consultar solo el día indicado)"
    }

    # * Determinar si es un día exacto o un rango
    if ([string]::IsNullOrWhiteSpace($Hasta)) {
        $dtHasta = $dtDesde
        $descripcion = "el día $($dtDesde.ToString('dd/MM/yyyy'))"
    } else {
        $dtHasta = ConvertTo-JiraDate -TextoFecha $Hasta
        if (-not $dtHasta) {
            Write-Host "[!] El formato de la fecha fin '$Hasta' no es válido." -ForegroundColor Red
            return
        }
        if ($dtHasta -lt $dtDesde) {
            Write-Host "[!] La fecha fin ($($dtHasta.ToString('dd/MM/yyyy'))) no puede ser menor a la fecha inicio ($($dtDesde.ToString('dd/MM/yyyy')))." -ForegroundColor Red
            return
        }
        $descripcion = "el periodo $($dtDesde.ToString('dd/MM/yyyy')) al $($dtHasta.ToString('dd/MM/yyyy'))"
    }

    $fechaIniStr = $dtDesde.ToString("yyyy-MM-dd 00:00")
    $fechaFinStr = $dtHasta.ToString("yyyy-MM-dd 23:59")

    $filtroJQL = "resolved >= `"$fechaIniStr`" AND resolved <= `"$fechaFinStr`""

    Invoke-GeneradorEncuestas `
        -FiltroFechaJQL $filtroJQL `
        -DescripcionPeriodo $descripcion
}

function Get-JiraTicketComments {

    [CmdletBinding()]
    param()

    # 1. Solicitar ticket
    $Ticket = (Read-Host "Ingrese el numero de ticket").Trim()

    if ([string]::IsNullOrWhiteSpace($Ticket)) {
        Write-Host "[!] Debe ingresar un ticket." -ForegroundColor Red
        return
    }

    try {

        # 2. Consultar todos los comentarios con paginacion
        $comentarios = @(Invoke-JiraPaginatedGet -Endpoint "/rest/api/2/issue/$Ticket/comment" -ItemsProperty "comments")

        # 4. Validar comentarios
        if ($comentarios.Count -eq 0) {
            Write-Host "[!] El ticket no tiene comentarios." -ForegroundColor Yellow
            return
        }

        # 5. Mostrar comentarios
        foreach ($comentario in ($comentarios | Sort-Object created)) {

            $autor   = $comentario.author.displayName
            $usuario = $comentario.author.name
            $fecha   = ([datetime]$comentario.created).ToString("dd/MM/yyyy HH:mm:ss")
            $texto   = $comentario.body

            Write-Host ""
            Write-Host "Autor: $autor ($usuario)" -ForegroundColor Cyan
            Write-Host "Fecha: $fecha" -ForegroundColor Yellow
            Write-Host "Comentario:" -ForegroundColor Green
            Write-Host $texto
            Write-Host "------------------------------------------------------------" -ForegroundColor DarkGray
        }

    }
    catch {
        Write-Host "[!] Error consultando Jira: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Get-JiraTicketHistory {

    [CmdletBinding()]
    param()

    # 1. Solicitar ticket
    $Ticket = (Read-Host "Ingrese el numero de ticket").Trim()

    if ([string]::IsNullOrWhiteSpace($Ticket)) {
        Write-Host "[!] Debe ingresar un ticket." -ForegroundColor Red
        return
    }

    try {

        # 2. Consultar historial de cambios
        $resultado = Invoke-JiraApi -Endpoint "/rest/api/2/issue/$($Ticket)?expand=changelog"

        # 4. Validar historial
        $historial = @($resultado.changelog.histories)

        if ($historial.Count -eq 0) {
            Write-Host "[!] El ticket no tiene historial de cambios." -ForegroundColor Yellow
            return
        }

        # 5. Mostrar historial
        foreach ($cambio in ($historial | Sort-Object created)) {

            # Obtener autor del cambio
            $autor = $null
            $usuario = $null

            if (-not [string]::IsNullOrWhiteSpace($cambio.author.displayName)) {
                $autor = $cambio.author.displayName
            }
            elseif (-not [string]::IsNullOrWhiteSpace($cambio.author.key)) {
                $autor = $cambio.author.key
            }
            else {
                $autor = "[AUTOR NO DISPONIBLE]"
            }

            # Obtener usuario de Jira
            if (-not [string]::IsNullOrWhiteSpace($cambio.author.name)) {
                $usuario = $cambio.author.name
            }
            elseif (-not [string]::IsNullOrWhiteSpace($cambio.author.key)) {
                $usuario = $cambio.author.key
            }
            else {
                $usuario = "DESCONOCIDO"
            }

            $fecha = ([datetime]$cambio.created).ToString("dd/MM/yyyy HH:mm:ss")

            foreach ($item in $cambio.items) {

                $campo = $item.field
                $valorOriginal = $item.fromString
                $nuevoValor = $item.toString

                if ([string]::IsNullOrWhiteSpace($valorOriginal)) {
                    $valorOriginal = "[VACIO]"
                }

                if ([string]::IsNullOrWhiteSpace($nuevoValor)) {
                    $nuevoValor = "[VACIO]"
                }

                Write-Host ""
                Write-Host "Autor: $autor ($usuario)" -ForegroundColor Cyan
                Write-Host "Fecha: $fecha" -ForegroundColor Yellow
                Write-Host "Campo: $campo" -ForegroundColor Green
                Write-Host "Valor Original: $valorOriginal" -ForegroundColor White
                Write-Host "Nuevo Valor: $nuevoValor" -ForegroundColor Magenta

                Write-Host "------------------------------------------------------------" -ForegroundColor DarkGray
            }
        }

    }
    catch {
        Write-Host "[!] Error consultando historial de Jira: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Get-JiraResueltosPorMesMicro {

    [CmdletBinding()]
    param()

    # ==========================================
    # 1. SOLICITAR MES Y AÑO
    # ==========================================

    $Mes = Read-Host "Ingrese el mes (01-12)"
    $Anio = Read-Host "Ingrese el año (Ejemplo: 2026)"

    $MesNumero = 0
    $AnioNumero = 0

    if (
        -not [int]::TryParse($Mes, [ref]$MesNumero) -or
        -not [int]::TryParse($Anio, [ref]$AnioNumero) -or
        $MesNumero -lt 1 -or
        $MesNumero -gt 12 -or
        $AnioNumero -lt 2000 -or
        $AnioNumero -gt 9998
    ) {
        Write-Host "[!] Mes o año invalido." -ForegroundColor Red
        return
    }

    $FechaInicio = Get-Date -Year $AnioNumero -Month $MesNumero -Day 1
    $FechaFin = $FechaInicio.AddMonths(1)

    # ==========================================
    # 2. CONFIGURACION
    # ==========================================

    $ValorBuscado = "REQUERIMIENTOS MICROINFORMATICA"

    $CamposBuscados = @(
        "assignee",
        "Encargado de la Atención"
    )

    $Resultados = [System.Collections.Generic.List[object]]::new()

    $TotalProcesados = 0
    $TotalErrores = 0
    $TotalHistorialesIncompletos = 0

    # ==========================================
    # 4. CONSULTA JQL
    # ==========================================

    $JQL = @"
project = SIS
AND issuetype in ("Incidencias - Sistemas", "Requerimientos - Sistemas")
AND "Encargado de la Atención" in (EM72972834, EM73099749, atencionesprogramadasmicroinformatica, "REQUERIMIENTOS MICROINFORMATICA", EM71747408, EM77169268, EM70368208, EM71548320, EM46487865, EM73104921, EM41468124, EM74174437, EM72647765, EM46739578, EM74660304, EM74549123, EM72478872, EM73110753, EM76314965, EM42313820, EM71014108, EM70445460, EM47881433, EM003867373, EM47051516, EM72478872, EM73149111, EM10644144, EM72844508, EM70668632, EM75368140, EM75391615, EM75555546, EM42771404)
AND status = Resuelto
AND resolved >= "$($FechaInicio.ToString('yyyy-MM-dd'))"
AND resolved < "$($FechaFin.ToString('yyyy-MM-dd'))"
ORDER BY resolved ASC
"@

    Write-Host ""
    Write-Host "==============================================" -ForegroundColor Cyan
    Write-Host " CONSULTANDO TICKETS RESUELTOS" -ForegroundColor Green
    Write-Host " PERIODO: $MesNumero/$AnioNumero" -ForegroundColor Yellow
    Write-Host "==============================================" -ForegroundColor Cyan

    try {

        # ==========================================
        # 5. BUSCAR TICKETS CON PAGINACION
        # ==========================================

        $CamposJQL = @(
            "summary",
            "issuetype",
            "customfield_11299",
            "resolutiondate",
            "customfield_13701",
            "customfield_13700"
        )

        $Tickets = @(Invoke-JiraJqlSearch -Jql $JQL -Fields $CamposJQL)
        $TotalTickets = $Tickets.Count

        Write-Host ""
        Write-Host "Tickets encontrados: $TotalTickets" -ForegroundColor Cyan
        Write-Host ""

        # ==========================================
        # 6. PROCESAR CADA TICKET
        # ==========================================

        foreach ($Ticket in $Tickets) {

                $TicketKey = $Ticket.key

                $TotalProcesados++

                $Porcentaje = [math]::Min(
                    100,
                    ($TotalProcesados / [math]::Max(1, $TotalTickets)) * 100
                )

                Write-Progress `
                    -Activity "Consultando tickets de Jira" `
                    -Status "Procesando $TicketKey ($TotalProcesados de $TotalTickets)" `
                    -PercentComplete $Porcentaje
                
                # ==========================================
                # OBTENER TIPO DE TICKET
                # ==========================================

                $TipoTicket = [string]$Ticket.fields.issuetype.name

                if ([string]::IsNullOrWhiteSpace($TipoTicket)) {
                    $TipoTicket = "[SIN TIPO]"
                }


                # ==========================================
                # OBTENER CATEGORIA DE CIERRE
                # ==========================================

                $CategoriaCierre = "[SIN CATEGORIA]"

                switch ($TipoTicket) {

                    "Incidencias - Sistemas" {

                        $CategoriaCierre = Get-JiraCategoriaCierre `
                            -Campo $Ticket.fields.customfield_13701

                    }

                    "Requerimientos - Sistemas" {

                        $CategoriaCierre = Get-JiraCategoriaCierre `
                            -Campo $Ticket.fields.customfield_13700

                    }

                }

                # ==========================================
                # 7. OBTENER RESUMEN
                # ==========================================

                $Resumen = $Ticket.fields.summary

                if ([string]::IsNullOrWhiteSpace($Resumen)) {
                    $Resumen = "[SIN RESUMEN]"
                }

                # ==========================================
                # 8. OBTENER ENCARGADO ACTUAL
                # ==========================================

                $CampoActual = $Ticket.fields.customfield_11299

                $EncargadoActual = "[SIN ASIGNAR]"

                if ($null -ne $CampoActual) {

                    $ValoresActuales = @(
                        foreach ($Elemento in @($CampoActual)) {

                            if ($null -eq $Elemento) {
                                continue
                            }

                            if ($Elemento -is [string]) {
                                $Elemento
                            }
                            elseif ($Elemento.displayName) {
                                $Elemento.displayName
                            }
                            elseif ($Elemento.value) {
                                $Elemento.value
                            }
                            elseif ($Elemento.name) {
                                $Elemento.name
                            }
                            else {
                                [string]$Elemento
                            }

                        }
                    )

                    $ValoresActuales = @(
                        $ValoresActuales |
                            Where-Object {
                                -not [string]::IsNullOrWhiteSpace($_)
                            }
                    )

                    if ($ValoresActuales.Count -gt 0) {
                        $EncargadoActual = $ValoresActuales -join ", "
                    }

                }

                # ==========================================
                # OBTENER FECHA DE RESOLUCION
                # ==========================================

                $FechaResolucion = $null

                if ($Ticket.fields.resolutiondate) {

                    $FechaResolucion = (
                        [datetimeoffset]::Parse(
                            $Ticket.fields.resolutiondate,
                            [System.Globalization.CultureInfo]::InvariantCulture
                        )
                    ).ToLocalTime().DateTime

                }

                # ==========================================
                # 9. CONSULTAR HISTORIAL DEL TICKET
                # ==========================================

                $UltimoCambio = $null

                try {

                    $Respuesta = Invoke-JiraApi `
                        -Endpoint "/rest/api/2/issue/$($TicketKey)?expand=changelog" `
                        -Session $global:jiraSession

                    $PaginaHistorial = @(
                        $Respuesta.changelog.histories |
                            Where-Object { $null -ne $_ }
                    )

                    # Detectar historial truncado
                    if (
                        $null -ne $Respuesta.changelog.total -and
                        $PaginaHistorial.Count -lt [int]$Respuesta.changelog.total
                    ) {

                        $TotalHistorialesIncompletos++

                        Write-Warning "Historial incompleto en $TicketKey. Recibidos: $($PaginaHistorial.Count). Total: $($Respuesta.changelog.total)."

                        # No generar una fecha potencialmente incorrecta
                        continue

                    }

                    # ==========================================
                    # 10. REVISAR HISTORIAL
                    # ==========================================

                    foreach ($Cambio in $PaginaHistorial) {

                        if ([string]::IsNullOrWhiteSpace($Cambio.created)) {
                            continue
                        }

                        $FechaCambio = [datetimeoffset]::Parse(
                            $Cambio.created,
                            [System.Globalization.CultureInfo]::InvariantCulture
                        )

                        $FechaLocal = $FechaCambio.ToLocalTime().DateTime

                        # ==========================================
                        # 11. FILTRAR FECHA DE DERIVACION
                        # ==========================================

                        if (
                            $FechaLocal -lt $FechaInicio -or
                            $FechaLocal -ge $FechaFin
                        ) {
                            continue
                        }

                        # ==========================================
                        # 12. VALIDAR CAMPOS Y NUEVO VALOR
                        # ==========================================

                        foreach ($Item in $Cambio.items) {

                            $Campo = [string]$Item.field
                            $NuevoValor = [string]$Item.toString

                            $CampoValido = (
                                $Campo -in $CamposBuscados -or
                                $Item.fieldId -eq "customfield_11299"
                            )

                            $ValorValido = (
                                $NuevoValor.Trim() -eq $ValorBuscado
                            )

                            if (-not ($CampoValido -and $ValorValido)) {
                                continue
                            }

                            # ==========================================
                            # 13. CONSERVAR ULTIMA DERIVACION
                            # ==========================================

                            if (
                                $null -eq $UltimoCambio -or
                                $FechaCambio -gt $UltimoCambio.FechaOriginal
                            ) {

                                $UltimoCambio = [PSCustomObject]@{
                                    FechaOriginal = $FechaCambio
                                    FechaLocal    = $FechaLocal
                                }

                            }

                        }

                    }

                    # ==========================================
                    # 14. AGREGAR TICKET AL REPORTE
                    # ==========================================

                    if ($null -ne $UltimoCambio) {

                        $Resultados.Add(

                            [PSCustomObject]@{

                                Ticket = $TicketKey

                                Tipo = $TipoTicket

                                Resumen = $Resumen

                                'Encargado de la Atención' = $EncargadoActual

                                'Ultima derivación (a micro)' = $UltimoCambio.FechaLocal

                                'Fecha de resolución' = $FechaResolucion

                                'Categoria Cierre' = $CategoriaCierre

                            }

                        )

                    }
                }
                catch {
                    $TotalErrores++

                    Write-Warning "Error consultando historial de ${TicketKey}: $($_.Exception.Message)"

                    continue
                }

            }

        Write-Progress `
            -Activity "Consultando tickets de Jira" `
            -Completed

        # ==========================================
        # 16. ORDENAR RESULTADOS
        # ==========================================

        $ResultadosOrdenados = @(
            $Resultados |
                Sort-Object 'Ultima derivación (a micro)' -Descending
        )

        # ==========================================
        # 17. MOSTRAR REPORTE
        # ==========================================

        Write-Host ""
        Write-Host "============================================================" -ForegroundColor Cyan
        Write-Host " REPORTE DE DERIVACIONES A MICROINFORMATICA" -ForegroundColor Green
        Write-Host " PERIODO: $MesNumero/$AnioNumero" -ForegroundColor Yellow
        Write-Host "============================================================" -ForegroundColor Cyan

        $Cultura = [System.Globalization.CultureInfo]::GetCultureInfo("es-ES")

        if ($ResultadosOrdenados.Count -eq 0) {

            Write-Host ""
            Write-Host "[!] No se encontraron derivaciones." -ForegroundColor Yellow

        }
        else {

            foreach ($Resultado in $ResultadosOrdenados) {

                # FECHA DE DERIVACION
                $FechaDerivacionTexto = "[SIN FECHA]"

                if ($Resultado.'Ultima derivación (a micro)') {

                    $FechaDerivacionTexto = (
                        $Resultado.'Ultima derivación (a micro)'
                    ).ToString(
                        "dd/MMM/yyyy HH:mm:ss",
                        $Cultura
                    )

                }

                # FECHA DE RESOLUCION
                $FechaResolucionTexto = "[SIN FECHA]"

                if ($Resultado.'Fecha de resolución') {

                    $FechaResolucionTexto = (
                        $Resultado.'Fecha de resolución'
                    ).ToString(
                        "dd/MMM/yyyy HH:mm:ss",
                        $Cultura
                    )

                }

                # IMPRIMIR TICKET
                Write-Host ""

                Write-Host "Ticket                      : " -NoNewline -ForegroundColor Cyan
                Write-Host $Resultado.Ticket -ForegroundColor White

                Write-Host "Tipo                        : " -NoNewline -ForegroundColor Cyan
                Write-Host $Resultado.Tipo -ForegroundColor White

                Write-Host "Resumen                     : " -NoNewline -ForegroundColor Cyan
                Write-Host $Resultado.Resumen -ForegroundColor White

                Write-Host "Encargado de la Atención    : " -NoNewline -ForegroundColor Cyan
                Write-Host $Resultado.'Encargado de la Atención' -ForegroundColor White

                Write-Host "Ultima derivación (a micro) : " -NoNewline -ForegroundColor Cyan
                Write-Host $FechaDerivacionTexto -ForegroundColor Yellow

                Write-Host "Fecha de resolución         : " -NoNewline -ForegroundColor Cyan
                Write-Host $FechaResolucionTexto -ForegroundColor Green

                Write-Host "Categoria Cierre            : " -NoNewline -ForegroundColor Cyan
                Write-Host $Resultado.'Categoria Cierre' -ForegroundColor Magenta
            }
        }

        # ==========================================
        # 18. RESUMEN
        # ==========================================

        Write-Host ""
        Write-Host "==============================================" -ForegroundColor Cyan
        Write-Host " RESUMEN DE CONSULTA" -ForegroundColor Green
        Write-Host "==============================================" -ForegroundColor Cyan

        Write-Host "Tickets resueltos encontrados : $TotalTickets" -ForegroundColor White
        Write-Host "Tickets procesados            : $TotalProcesados" -ForegroundColor White
        Write-Host "Tickets derivados             : $($ResultadosOrdenados.Count)" -ForegroundColor Green
        Write-Host "Errores de consulta           : $TotalErrores" -ForegroundColor Yellow
        Write-Host "Historiales incompletos       : $TotalHistorialesIncompletos" -ForegroundColor Yellow

        Write-Host ""

        # ==========================================
        # 19. EXPORTAR REPORTE A CSV
        # ==========================================

        Write-Host ""
        Write-Host "==============================================" -ForegroundColor Cyan
        Write-Host " EXPORTANDO REPORTE A CSV" -ForegroundColor Green
        Write-Host "==============================================" -ForegroundColor Cyan

        # Ruta del archivo CSV
        $RutaCSV = "C:\Temp\Derivaciones_Micro_${MesNumero}_${AnioNumero}.csv"

        # Crear carpeta si no existe
        $CarpetaCSV = Split-Path $RutaCSV -Parent

        if (-not (Test-Path $CarpetaCSV)) {
            New-Item -ItemType Directory -Path $CarpetaCSV -Force | Out-Null
        }

        # Exportar resultados
        $ResultadosOrdenados |
            Select-Object `
                Ticket,
                Tipo,
                Resumen,
                'Encargado de la Atención',
                @{
                    Name = 'Ultima derivación (a micro)'
                    Expression = {
                        if ($_.'Ultima derivación (a micro)') {
                            $_.'Ultima derivación (a micro)'.ToString(
                                "dd/MMM/yyyy HH:mm:ss",
                                $Cultura
                            )
                        }
                        else {
                            "[SIN FECHA]"
                        }
                    }
                },
                @{
                    Name = 'Fecha de resolución'
                    Expression = {
                        if ($_.'Fecha de resolución') {
                            $_.'Fecha de resolución'.ToString(
                                "dd/MMM/yyyy HH:mm:ss",
                                $Cultura
                            )
                        }
                        else {
                            "[SIN FECHA]"
                        }
                    }
                },
                'Categoria Cierre' |
            Export-Csv `
                -Path $RutaCSV `
                -Delimiter ";" `
                -NoTypeInformation `
                -Encoding UTF8

        Write-Host ""
        Write-Host "[OK] Reporte exportado correctamente." -ForegroundColor Green
        Write-Host "Archivo: $RutaCSV" -ForegroundColor Yellow
    } catch {
        Write-Host "[!] ERROR CONSULTANDO JIRA" -ForegroundColor Red

        Write-Host "Mensaje: $($_.Exception.Message)"

        $Response = $_.Exception.Response

        if ($Response) {
            Write-Host "Codigo HTTP: $([int]$Response.StatusCode)"

            $Stream = $Response.GetResponseStream()
            $Reader = New-Object System.IO.StreamReader($Stream)

            $Detalle = $Reader.ReadToEnd()

            Write-Host "DETALLE DEL ERROR:"
            Write-Host $Detalle

            $Reader.Dispose()
        }
    }
}

function Get-JiraPreparacionEquipos {
    [CmdletBinding()]
    param ()

    # Solicitar cantidad de tickets
    do {
        $entrada = Read-Host "Ingrese cantidad de tickets a consultar"

        $Limite = 0
        $valido = [int]::TryParse($entrada, [ref]$Limite)

        if (-not $valido -or $Limite -lt 1) {
            Write-Host "[!] Ingresa un número entero mayor a 0." -ForegroundColor Yellow
        }

    } while (-not $valido -or $Limite -lt 1)

    Write-Host "[INFO] Consultando los últimos $Limite tickets..." -ForegroundColor Cyan

    # 1. Consulta JQL
    $jql = @"
project = SIS
AND summary ~ "PREPARACION DE EQUIPO"
AND issuetype in ("Incidencias - Sistemas", "Requerimientos - Sistemas")
AND status = Resuelto
ORDER BY resolved DESC
"@

    # 2. Campos necesarios
    $campos = @(
        "issuetype",
        "resolutiondate",
        "customfield_13700",
        "customfield_13701",
        "customfield_11299"
    )

    try {

        # 3. Consultar Jira
        $issues = @(Invoke-JiraJqlSearch -Jql $jql -Fields $campos -MaxItems $Limite)

        if ($issues.Count -eq 0) {
            Write-Host "[!] No se encontraron tickets." -ForegroundColor Yellow
            return
        }

        # 4. Procesar resultados
        $lista = @(
            foreach ($issue in $issues) {

                $f = $issue.fields

                # Categoria segun tipo de ticket
                if ($f.issuetype.name -eq "Incidencias - Sistemas") {
                    $categoriaRaw = $f.customfield_13701
                }
                else {
                    $categoriaRaw = $f.customfield_13700
                }

                # Obtener categoria principal y subcategoria
                if ($null -eq $categoriaRaw) {
                    $categoria = "Sin categoria"
                } 
                else {
                    $categoriaPrincipal = $categoriaRaw.value
                    $subcategoria = $categoriaRaw.child.value

                    if ($categoriaPrincipal -and $subcategoria) {
                        $categoria = "$categoriaPrincipal > $subcategoria"
                    }
                    elseif ($categoriaPrincipal) {
                        $categoria = $categoriaPrincipal
                    }
                    elseif ($subcategoria) {
                        $categoria = $subcategoria
                    }
                    else {
                        $categoria = "Sin categoria"
                    }
                }

                # Encargado de la atencion
                $encargadoRaw = $f.customfield_11299

                if ($null -eq $encargadoRaw) {
                    $encargado = "Sin encargado"
                }
                elseif ($encargadoRaw.displayName) {
                    $encargado = $encargadoRaw.displayName
                }
                elseif ($encargadoRaw.value) {
                    $encargado = $encargadoRaw.value
                }
                else {
                    $encargado = "$encargadoRaw"
                }

                # Fecha de resolución
                $fechaResolucion = "Sin resolver"

                if ($f.resolutiondate) {
                    $fechaResolucion = ([datetimeoffset]::Parse(
                        $f.resolutiondate
                    )).ToLocalTime().ToString("dd/MM/yyyy HH:mm")
                }

                [PSCustomObject]@{
                    Ticket = $issue.key
                    Categoria = $categoria
                    Encargado = $encargado
                    FechaResolucion = $fechaResolucion
                }
            }
        )

        # 6. Mostrar tabla
        Write-Host ""
        Write-Host "========== PREPARACION DE EQUIPOS ==========" -ForegroundColor Cyan

        $lista |
            Format-Table Ticket, Categoria, Encargado, FechaResolucion -AutoSize |
            Out-Host

        Write-Host "[OK] Total de tickets: $($lista.Count)" -ForegroundColor Green

        return $lista

    }
    catch {
        Write-Host "[!] Error consultando Jira: $($_.Exception.Message)" -ForegroundColor Red
    }
}

# TODO: Agregar aquí futuras funciones operativas de Jira (ej: Get-JiraTicket, Set-JiraStatus, etc.)

# * ==============================================================================
# * 4. MENÚ PRINCIPAL INTERACTIVO
# * ==============================================================================

function Show-MainMenu {
    while ($true) {
        Write-Host ""
        Write-Host "======================================================================" -ForegroundColor Cyan
        Write-Host "                  GESTIÓN Y AUTOMATIZACIÓN DE JIRA                    " -ForegroundColor Yellow
        Write-Host "======================================================================" -ForegroundColor Cyan
        Write-Host "  [1]  Identificar Custom Fields de un Ticket"
        Write-Host "  [2]  Consultar mis Tickets GDS Abiertos"
        Write-Host "  [3]  Generar Encuestas de Satisfacción (Tickets Resueltos Hoy)"
        Write-Host "  [4]  Generar Encuestas por Fecha Específica o Rango de Días"
        Write-Host "  [5]  Consultar Comentarios de un Ticket"
        Write-Host "  [6]  Consultar Histórico de Cambios de un Ticket"
        Write-Host "  [7]  Consultar Tickets Resueltos por Mes (Microinformática)"
        Write-Host "  [8]  Consultar Últimos Tickets de Preparación de Equipos"
        Write-Host "  [9]  Actualizar Contraseña de Jira"
        Write-Host "  [10] Cerrar Sesión Jira"
        Write-Host ""
        Write-Host "  [0]  Salir" -ForegroundColor Red
        Write-Host "======================================================================" -ForegroundColor Cyan

        $opcion = Read-Host "Selecciona una opción [0-9]"

        switch ($opcion) {
            '1'  {
                $ticket = Read-Host "Ingresa el ticket Jira"

                if ([string]::IsNullOrWhiteSpace($ticket)) {
                    $ticket = "SIS-2012351"
                }

                Get-JiraTicketCustomFields -Ticket $ticket

                break
            }
            '2'  { Get-JiraGDSAbiertos; break }
            '3'  { Invoke-EncuestaSatisfaccion; break }
            '4'  { Invoke-EncuestaSatisfaccionRango; break }
            '5'  { Get-JiraTicketComments; break }
            '6'  { Get-JiraTicketHistory; break }
            '7'  { Get-JiraResueltosPorMesMicro; break }
            '8'  { Get-JiraPreparacionEquipos; break }
            '9'  { Set-JiraPassword; break }
            '10' { Disconnect-Jira; break }
            '0'  {
                Write-Host "`nSaliendo del programa. ¡Hasta pronto!`n" -ForegroundColor Green
                return
            }
            default {
                Write-Host "[!] Opción inválida. Elige un número del 0 al 7." -ForegroundColor Red
                continue
            }
        }

        # * Preguntar si desea volver al menú principal o salir
        Write-Host ""
        $volver = Read-Host "¿Deseas volver al menú principal? [S]í / [N]o para salir"
        if ($volver.Trim() -notmatch '^[sS]') {
            Write-Host "`nSesión finalizada. ¡Hasta pronto!`n" -ForegroundColor Green
            return
        }
    }
}

# * ==============================================================================
# * 5. ENTRADA PRINCIPAL / CONTROLADOR DE PARÁMETROS
# * ==============================================================================

if ($Encuestas) {
    Invoke-EncuestaSatisfaccion
} elseif ($ActualizarPassword) {
    Set-JiraPassword
} elseif ($Fecha) {
    Invoke-EncuestaSatisfaccionRango -Desde $Fecha -Hasta $Fecha
} elseif ($FechaDesde) {
    Invoke-EncuestaSatisfaccionRango -Desde $FechaDesde -Hasta $FechaHasta
} else {
    Show-MainMenu
}