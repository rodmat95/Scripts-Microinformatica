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
# * 2. VALIDACIÓN E IMPORTACIÓN RESILIENTE DEL MÓDULO ACTIVE DIRECTORY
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