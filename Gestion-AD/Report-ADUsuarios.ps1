<#
    Report-ADUsuarios.ps1
    Version: 1.1
    Reporte y exportación de usuarios de Active Directory a formato CSV

    Requisitos:
    - Active Directory Module for Windows PowerShell
#>

# * ==============================================================================
# * 1. DEFINICIÓN DE FECHA Y RUTA DE SALIDA
# * ==============================================================================
$fecha = Get-Date -Format "yyyyMMdd_HHmm"
$rutaSalida = "C:\Reportes\AD_Usuarios_$fecha.csv"

# * Crear la carpeta de destino si no existe
$carpeta = Split-Path $rutaSalida
if (-not (Test-Path $carpeta)) {
    New-Item -ItemType Directory -Path $carpeta | Out-Null
}

# * ==============================================================================
# * 2. COMPROBACIÓN E IMPORTACIÓN CONDICIONAL DEL MÓDULO
# * ==============================================================================
if (-not (Get-Module -Name ActiveDirectory)) {
    Import-Module ActiveDirectory -ErrorAction SilentlyContinue
}

# * ==============================================================================
# * 3. CONSULTA Y EXPORTACIÓN DE USUARIOS
# * ==============================================================================
Get-ADUser -Filter * -Properties sAMAccountName, displayName, title, mobile, mail, physicalDeliveryOfficeName `
| Select-Object `
    @{Name="Matricula"; Expression = { $_.sAMAccountName }},
    @{Name="Nombre";    Expression = { $_.displayName }},
    @{Name="Puesto";    Expression = { $_.title }},
    @{Name="Movil";     Expression = { $_.mobile }},
    @{Name="Correo";    Expression = { $_.mail }},
    @{Name="Oficina";   Expression = { $_.physicalDeliveryOfficeName }} |
Export-Csv -Path $rutaSalida -NoTypeInformation -Encoding UTF8 -Delimiter ';'

Write-Host "Exportación completada: $rutaSalida"