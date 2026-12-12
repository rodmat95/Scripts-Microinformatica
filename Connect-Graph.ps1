<#

## Mensajes de Teams:

*ChatMessage.Send
*Chat.ReadWrite
*User.Read.All
Chat.Read
ChannelMessage.Send
Team.ReadBasic.All
TeamsAppInstallation.ReadWriteSelfForUser

#>

# ==============================================================================
# FUNCIÓN: CONECTAR A MICROSOFT GRAPH
# ==============================================================================

function Connect-Graph {
    [CmdletBinding()]
    param (
        [switch]$Forzar
    )

    Import-Module Microsoft.Graph.Authentication -ErrorAction Stop

    if ($Forzar) {
        Disconnect-MgGraph -ErrorAction SilentlyContinue | Out-Null
    }

    try {
        Connect-MgGraph -ErrorAction Stop

        $contexto = Get-MgContext -ErrorAction Stop

        if (-not $contexto -or -not $contexto.Account) {
            throw "No se pudo establecer la sesión de Microsoft Graph."
        }

        Write-Host "Autenticado en Microsoft Graph: $($contexto.Account)" -ForegroundColor Green

        return $contexto

    } catch {
        Write-Host "Error de autenticación: $($_.Exception.Message)" -ForegroundColor Red

        throw
    }
}

# ==============================================================================
# FUNCIÓN: VALIDAR SESIÓN DE MICROSOFT GRAPH
# ==============================================================================

function Test-GraphSession {
    [CmdletBinding()]
    param()

    try {
        $contexto = Get-MgContext -ErrorAction Stop

        # Comprobar que existe un contexto autenticado
        if (-not $contexto -or -not $contexto.Account) {
            return $false
        }

        # Validar que la sesión puede acceder a Microsoft Graph.
        # El endpoint /me requiere autenticación delegada.
        Invoke-MgGraphRequest `
            -Method GET `
            -Uri 'https://graph.microsoft.com/v1.0/me?$select=id' `
            -ErrorAction Stop | Out-Null

        return $true
    } catch {
        return $false
    }
}

# ==============================================================================
# INICIALIZAR Y VALIDAR LA SESIÓN
# ==============================================================================

Import-Module Microsoft.Graph.Authentication -ErrorAction Stop
   
# Si la sesión es válida, se reutiliza.
# Si no existe o ha expirado, se intenta conectar.
if (Test-GraphSession) {
    Write-Host "`nSesión activa de Microsoft Graph detectada." -ForegroundColor Green

} else {
    Write-Host "`nNo hay una sesión válida de Microsoft Graph." -ForegroundColor Yellow

    Write-Host "Ejecutando autenticación..." -ForegroundColor Cyan

    Connect-Graph | Out-Null

    # Comprobar que la autenticación ha funcionado
    if (-not (Test-GraphSession)) {
        throw "No se pudo validar la sesión de Microsoft Graph."
    }

    Write-Host "Sesión validada correctamente." -ForegroundColor Green
}

# ==============================================================================
# FUNCIÓN: OBTENER Y MOSTRAR INFORMACIÓN DE LA SESIÓN
# ==============================================================================

function Get-GraphSessionInfo {
    [CmdletBinding()]
    param()

    $contexto = Get-MgContext -ErrorAction Stop

    if (-not $contexto -or -not $contexto.Account) {
        throw "No existe una sesión autenticada de Microsoft Graph."
    }

    # --------------------------------------------------------------------------
    # OBTENER Y ORDENAR LOS PERMISOS
    # --------------------------------------------------------------------------

    $scopes = @(
        $contexto.Scopes |
            Where-Object {
                -not [string]::IsNullOrWhiteSpace($_)
            } |
            Sort-Object -Unique
    )

    # --------------------------------------------------------------------------
    # MOSTRAR INFORMACIÓN DE LA SESIÓN
    # --------------------------------------------------------------------------

    Write-Host "`n============================================" -ForegroundColor DarkCyan

    Write-Host "       SESIÓN MICROSOFT GRAPH" -ForegroundColor Cyan

    Write-Host "============================================" -ForegroundColor DarkCyan

    Write-Host ("Cuenta         : {0}" -f $contexto.Account)
    Write-Host ("Tenant ID      : {0}" -f $contexto.TenantId)
    Write-Host ("Tipo auth.     : {0}" -f $contexto.AuthType)
    Write-Host ("Entorno        : {0}" -f $contexto.Environment)

    Write-Host "`nPermisos / Scopes ($($scopes.Count)):" -ForegroundColor Cyan

    if ($scopes.Count -gt 0) {
        foreach ($scope in $scopes) {
            Write-Host ("  - {0}" -f $scope) -ForegroundColor Gray

        }
    } else {
        Write-Host "  No hay scopes delegados expuestos en el contexto." -ForegroundColor Yellow

    }

    Write-Host "`n============================================" -ForegroundColor DarkCyan

    # --------------------------------------------------------------------------
    # DEVOLVER OBJETO CON EL CONTEXTO Y LOS PERMISOS
    # --------------------------------------------------------------------------

    [PSCustomObject]@{
        Cuenta      = $contexto.Account
        TenantId    = $contexto.TenantId
        AuthType    = $contexto.AuthType
        Environment = $contexto.Environment
        Scopes      = $scopes
        Contexto    = $contexto
    }
}

# ==============================================================================
# MOSTRAR INFORMACIÓN Y GUARDAR LA SESIÓN
# ==============================================================================

$global:GraphSession = Get-GraphSessionInfo