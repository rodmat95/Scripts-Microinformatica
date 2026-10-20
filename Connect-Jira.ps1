<#

customfield_11298 = "Nombre del Usuario Afectado"
customfield_11300 = "Usuario Solicitante"
customfield_11275 = "Nº Anexo y/o Celular"
customfield_34404 = "Nombre de Equipo"
customfield_11299 = "Encargado de la Atención"

#>

function Connect-Jira($Usuario, $Password) {
    $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession

    $body = @{ username = $Usuario; password = $Password } | ConvertTo-Json

    $null = Invoke-RestMethod `
        -Uri "https://mesadeayuda.domibco.com.pe:8443/rest/auth/1/session" `
        -Method Post `
        -ContentType "application/json" `
        -Body $body `
        -WebSession $session

    return $session
}

function Test-JiraSession($Session) {
    if ($null -eq $Session) {
        return $false
    }

    try {
        Invoke-RestMethod `
            -Uri "https://mesadeayuda.domibco.com.pe:8443/rest/api/2/myself" `
            -Method Get `
            -WebSession $Session `
            -ErrorAction Stop | Out-Null

        return $true
    }
    catch {
        return $false
    }
}

# Inicializar la variable de sesión
if (-not (Get-Variable jiraSession -Scope Global -ErrorAction SilentlyContinue)) {
    $global:jiraSession = $null
}

# Validar sesión
if (Test-JiraSession $global:jiraSession) {
    Write-Host "Autenticado en Jira"
}
else {
    Write-Host "No autenticado o sesión expirada"

    # Autenticar
    Write-Host "Ejecutando autenticacion"

    $PswdFile = "C:\Users\em72647765\Documents\EM72647765"

    try {
        $SecurePswd = Get-Content $PswdFile | ConvertTo-SecureString

        $BSTR = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecurePswd)
        try {
            $Pswd = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($BSTR)
            $global:jiraSession = Connect-Jira "EM72647765" $Pswd

            if (Test-JiraSession $global:jiraSession) {
                Write-Host "Autenticacion exitosa en Jira"
            }
            else {
                $global:jiraSession = $null
                Write-Host "No se pudo validar la sesion de Jira"
            }
        }
        finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($BSTR)
            Remove-Variable Pswd -ErrorAction SilentlyContinue
        }
    }
    catch {
        $global:jiraSession = $null
        Write-Host "Error al autenticar en Jira: $($_.Exception.Message)"
    }
}