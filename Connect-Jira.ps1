<#
* ==============================================================================
* CAMPOS PERSONALIZADOS (CUSTOM FIELDS) DE JIRA:
*   customfield_11298 = "Nombre del Usuario Afectado"
*   customfield_11300 = "Usuario Solicitante"
*   customfield_11275 = "Nº Anexo y/o Celular"
*   customfield_34404 = "Nombre de Equipo"
*   customfield_11299 = "Encargado de la Atención" (Analista)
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

# * ==============================================================================
# * 3. FUNCIONES DE EJECUCIÓN (OPERATIVAS)
# * ==============================================================================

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

    # * 1. Validar sesión existente o desencadenar conexión si se está desconectado
    $session = Get-JiraSession
    if (-not $session) {
        Write-Host "[!] Operación cancelada: No se pudo conectar a Jira." -ForegroundColor Red
        return
    }

    # * 2. Construir la consulta JQL con el filtro de fecha especificado
    $jql = @"
project = SIS
AND issuetype in ("Incidencias - Sistemas", "Requerimientos - Sistemas")
AND status = Resuelto
AND $FiltroFechaJQL
AND cf[11299] = $Analista
ORDER BY resolved DESC
"@

    $body = @{
        jql        = $jql
        startAt    = 0
        maxResults = 1000
        fields     = @(
            "summary",
            "customfield_11298",
            "customfield_11300"
        )
    } | ConvertTo-Json -Depth 10

    Write-Host "`n[i] Consultando tickets resueltos ($DescripcionPeriodo) para el analista '$Analista'..." -ForegroundColor Cyan

    try {
        $resultado = Invoke-RestMethod `
            -Uri "$BaseUrl/rest/api/2/search" `
            -Method Post `
            -ContentType "application/json" `
            -Body $body `
            -WebSession $session `
            -ErrorAction Stop

        if (-not $resultado.issues -or $resultado.issues.Count -eq 0) {
            Write-Host "`n[i] No se encontraron incidencias o requerimientos resueltos en $DescripcionPeriodo." -ForegroundColor Yellow
            return
        }

        Write-Host "[OK] Se encontraron $($resultado.issues.Count) ticket(s) resuelto(s).`n" -ForegroundColor Green

        foreach ($issue in $resultado.issues) {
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

        Write-Host "[FIN] Total de casos procesados: $($resultado.issues.Count)" -ForegroundColor Green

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
        Write-Host "  [1] Generar Encuestas de Satisfacción (Tickets Resueltos Hoy)"
        Write-Host "  [2] Generar Encuestas por Fecha Específica o Rango de Días"
        Write-Host "  [3] Actualizar Contraseña de Jira"
        Write-Host "  [4] Cerrar Sesión Jira"
        Write-Host "  [0] Salir"
        Write-Host "======================================================================" -ForegroundColor Cyan

        $opcion = Read-Host "Selecciona una opción [0-4]"

        switch ($opcion) {
            '1' { Invoke-EncuestaSatisfaccion; break }
            '2' { Invoke-EncuestaSatisfaccionRango; break }
            '3' { Set-JiraPassword; break }
            '4' {
                Disconnect-Jira
                break
            }
            '0' {
                Write-Host "`nSaliendo del programa. ¡Hasta pronto!`n" -ForegroundColor Green
                return
            }
            default {
                Write-Host "[!] Opción inválida. Elige un número del 0 al 4." -ForegroundColor Red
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