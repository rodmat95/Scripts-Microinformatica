#Crear la contraseña encryptada
<#
Read-Host "Contraseña" -AsSecureString |
    ConvertFrom-SecureString |
    Set-Content C:\Temp\AdmLocalSrvWindows
#>

#Cambiar la contraseña
param(
    [string]$Hostname
) 

if ([string]::IsNullOrWhiteSpace($Hostname)) { 
    $Hostname = Read-Host "Hostname" 
}

$Password = Get-Content "C:\Users\em72647765\Documents\AdmLocalSrvWindows" |
    ConvertTo-SecureString

#$Hostname = Read-Host "Nombre del equipo"

$resultado = Invoke-Command -ComputerName $Hostname -ErrorAction Stop -ScriptBlock {
    param($Pwd)

    Set-LocalUser -Name "AdmLocalSrvWindows" -Password $Pwd -ErrorAction Stop

    # Desbloquear la cuenta si está bloqueada
    $User = Get-LocalUser -Name "AdmLocalSrvWindows"

    if ($User.Enabled -eq $false) {
        Enable-LocalUser -Name "AdmLocalSrvWindows"
    }

    [PSCustomObject]@{
        Equipo  = $env:COMPUTERNAME
        Usuario = "AdmLocalSrvWindows"
        Estado  = "Contraseña actualizada correctamente"
        Fecha   = Get-Date
    }
} -ArgumentList $Password

$resultado