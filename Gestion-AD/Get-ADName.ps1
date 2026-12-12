param(
    [string]$Dato
)

if ([string]::IsNullOrWhiteSpace($Dato)) { 
    $Dato = Read-Host "Matricula" 
}

# * ==============================================================================
# * VALIDACIÓN E IMPORTACIÓN RESILIENTE DEL MÓDULO ACTIVE DIRECTORY
# * ==============================================================================
if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
    Write-Host "`n[ERROR] El módulo 'ActiveDirectory' no está instalado en este equipo." -ForegroundColor Red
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

$User = Get-ADUser -Filter "SamAccountName -eq '$Dato' -or Initials -eq '$Dato'" -Properties DisplayName

if ($User) {
    $User.DisplayName
} else {
    "Usuario no encontrado"
}

#Write-Host (Get-ADUser -Filter "SamAccountName -eq '$Dato' -or Initials -eq '$Dato'" -Properties DisplayName -ErrorAction SilentlyContinue).DisplayName ?? "Usuario no encontrado"

<#
try {
    $Usuario = Get-ADUser -Identity $SamAccountName -Properties DisplayName

    #Write-Host "sAMAccountName : $($Usuario.SamAccountName)"
    #Write-Host "Nombre         : $($Usuario.Name)"
    #Write-Host "Nombre Visible : $($Usuario.DisplayName)"

    Write-Host "$($Usuario.DisplayName)"
}
catch {
    Write-Host "El usuario '$SamAccountName' no fue encontrado en Active Directory." -ForegroundColor Red
}
#>