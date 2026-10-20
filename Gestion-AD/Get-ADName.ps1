param(
    [string]$Dato
)

if ([string]::IsNullOrWhiteSpace($Dato)) { 
    $Dato = Read-Host "Matricula" 
}

# * Importar el módulo solo si no está presente en la sesión actual
if (-not (Get-Module -Name ActiveDirectory)) {
    Import-Module ActiveDirectory -UseWindowsPowerShell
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