<#
    Mover-EquiposAD.ps1
    Version: 1.0
    Editor: Stefanini - Rodrigo Ortiz

    Requisitos:
    Windows Powershell 5.1
    Active Directory Module for Windows PowerShell
#>

# ============================================================
# VALIDAR MÓDULO ACTIVE DIRECTORY
# ============================================================

$ADModule = Get-Module -ListAvailable -Name ActiveDirectory

if (-not $ADModule) {
    Write-Host ""
    Write-Host "ERROR: El módulo ActiveDirectory no está instalado en este equipo." -ForegroundColor Red
    Write-Host "Instala RSAT: Active Directory Domain Services and Lightweight Directory Tools." -ForegroundColor Yellow
    exit
}

# Verificar si ya está cargado
if (-not (Get-Module -Name ActiveDirectory)) {
    try {
        Import-Module ActiveDirectory -ErrorAction Stop
        Write-Host "Módulo ActiveDirectory cargado correctamente." -ForegroundColor Green
        Write-Host ""
    }
    catch {
        Write-Host "ERROR: No se pudo cargar el módulo ActiveDirectory." -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
        exit
    }
}
else {
    Write-Host "Módulo ActiveDirectory ya se encuentra cargado." -ForegroundColor Cyan
    Write-Host ""
}

# ============================================================
# CONFIGURACIÓN
# ============================================================

# Grupo que deben tener TODOS los equipos
$BitlockerGroup = "Bitlocker_Devices_Cloud"

# ============================================================
# OUs DESTINO
# ============================================================

$Laptop_OU   = "OU=Laptop,OU=PcOficinaPrincipal,OU=Equipos,OU=MIBANCO,DC=domibco,DC=com,DC=pe"
$OP_OU       = "OU=Win10,OU=PcOficinaPrincipal,OU=Equipos,OU=MIBANCO,DC=domibco,DC=com,DC=pe"
$Analista_OU = "OU=Analistas,OU=PcAgencias,OU=Equipos,OU=MIBANCO,DC=domibco,DC=com,DC=pe"
$Cajero_OU   = "OU=Cajeros,OU=PcAgencias,OU=Equipos,OU=MIBANCO,DC=domibco,DC=com,DC=pe"
$Jefes_OU    = "OU=JefesOficina,OU=PcAgencias,OU=Equipos,OU=MIBANCO,DC=domibco,DC=com,DC=pe"

# ============================================================
# FUNCIÓN PARA MOSTRAR LA RUTA DE LA OU
# ============================================================

function ConvertTo-OUPath {
    param (
        [Parameter(Mandatory = $true)]
        [string]$DistinguishedName
    )

    [string[]]$Ruta = $DistinguishedName -split ',' |
        Where-Object { $_ -like 'OU=*' } |
        ForEach-Object { $_ -replace '^OU=', '' }

    [Array]::Reverse($Ruta)

    if ($Ruta.Count -gt 0) {
        return $Ruta -join "\"
    }

    return "MIBANCO"
}

# ============================================================
# VERIFICAR QUE EXISTA EL GRUPO BITLOCKER
# ============================================================

try {

    $BitlockerGroupObject = Get-ADGroup `
        -Identity $BitlockerGroup `
        -ErrorAction Stop

}
catch {

    Write-Host ""
    Write-Host "ERROR: No se encontró el grupo '$BitlockerGroup'." -ForegroundColor Red
    Write-Host "Verifica que el grupo exista en Active Directory." -ForegroundColor Yellow
    exit
}

# ============================================================
# INGRESAR HOSTNAMES
# ============================================================

$Hostnames = (Read-Host "Escribe los Hostname separados por comas").Split(",") |
    ForEach-Object {
        $_.Trim().ToUpper()
    } |
    Where-Object {
        $_ -ne ""
    }

# ============================================================
# PROCESAR EQUIPOS
# ============================================================

foreach ($Hostname in $Hostnames) {

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor DarkGray
    Write-Host "Procesando: $Hostname" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor DarkGray

    # ========================================================
    # DETERMINAR OU DESTINO SEGÚN HOSTNAME
    # ========================================================

    $TargetOU = $null

    switch -Wildcard ($Hostname) {

        # ----------------------------------------------------
        # Laptop
        # ----------------------------------------------------
        "L12*" {
            $TargetOU = $Laptop_OU
            break
        }

        # ----------------------------------------------------
        # Oficina Principal
        # ----------------------------------------------------
        "P12*" {
            $TargetOU = $OP_OU
            break
        }

        # ----------------------------------------------------
        # Analistas
        # ----------------------------------------------------
        "*ADN*" {
            $TargetOU = $Analista_OU
            break
        }

        "*ABS*" {
            $TargetOU = $Analista_OU
            break
        }

        "*EBS*" {
            $TargetOU = $Analista_OU
            break
        }

        "*EDN*" {
            $TargetOU = $Analista_OU
            break
        }

        "*EDR*" {
            $TargetOU = $Analista_OU
            break
        }

        "*ECP*" {
            $TargetOU = $Analista_OU
            break
        }

        # ----------------------------------------------------
        # Cajeros
        # ----------------------------------------------------
        "*RBS*" {
            $TargetOU = $Cajero_OU
            break
        }

        "*RP*" {
            $TargetOU = $Cajero_OU
            break
        }

        # ----------------------------------------------------
        # Jefes
        # ----------------------------------------------------
        "*JBS*" {
            $TargetOU = $Jefes_OU
            break
        }

        "*JN*" {
            $TargetOU = $Jefes_OU
            break
        }

        "*GA*" {
            $TargetOU = $Jefes_OU
            break
        }
    }

    # ========================================================
    # BUSCAR EQUIPO EN ACTIVE DIRECTORY
    # ========================================================

    try {

        $Computer = Get-ADComputer `
            -Identity $Hostname `
            -Properties DistinguishedName,MemberOf `
            -ErrorAction Stop

    }
    catch {

        Write-Host "Equipo no encontrado: $Hostname" -ForegroundColor Red
        continue
    }

    # ========================================================
    # VALIDAR / AGREGAR GRUPO BITLOCKER
    # ========================================================

    Write-Host ""
    Write-Host "--- Validación BitLocker ---" -ForegroundColor Cyan

    # Comprobar directamente si el grupo está en MemberOf
    $IsBitlockerMember = $false

    if ($Computer.MemberOf) {

        $IsBitlockerMember = $Computer.MemberOf -contains $BitlockerGroupObject.DistinguishedName
    }

    if ($IsBitlockerMember) {

        Write-Host "Miembro de : $BitlockerGroup" -ForegroundColor Green
        Write-Host "Estado     : YA ES MIEMBRO" -ForegroundColor Green

    }
    else {

        Write-Host "Miembro de : $BitlockerGroup" -ForegroundColor Yellow
        Write-Host "Estado     : NO ES MIEMBRO" -ForegroundColor Yellow
        Write-Host "Acción     : Agregando equipo al grupo..." -ForegroundColor Cyan

        try {

            Add-ADGroupMember `
                -Identity $BitlockerGroupObject `
                -Members $Computer `
                -ErrorAction Stop

            Write-Host "Estado     : AGREGADO CORRECTAMENTE" -ForegroundColor Green

        }
        catch {

            Write-Host "ERROR      : No se pudo agregar al grupo." -ForegroundColor Red
            Write-Host $_.Exception.Message -ForegroundColor Red
        }
    }

    # ========================================================
    # VALIDAR SI EXISTE REGLA DE OU
    # ========================================================

    if (-not $TargetOU) {

        Write-Host ""
        Write-Host "No existe una regla de OU para: $Hostname" -ForegroundColor Yellow
        Write-Host "La validación de BitLocker sí fue realizada." -ForegroundColor DarkYellow
        continue
    }

    # ========================================================
    # OBTENER RUTAS ORIGEN Y DESTINO
    # ========================================================

    $RutaOrigen  = ConvertTo-OUPath $Computer.DistinguishedName
    $RutaDestino = ConvertTo-OUPath $TargetOU

    Write-Host ""
    Write-Host "--- Movimiento de OU ---" -ForegroundColor Cyan
    Write-Host "Equipo : $Hostname" -ForegroundColor White
    Write-Host "Origen : $RutaOrigen" -ForegroundColor Yellow
    Write-Host "Destino: $RutaDestino" -ForegroundColor Green

    # ========================================================
    # VERIFICAR SI YA ESTÁ EN LA OU DESTINO
    # ========================================================

    $OUActual = $Computer.DistinguishedName -replace '^CN=[^,]+,', ''

    if ($OUActual -eq $TargetOU) {

        Write-Host "El equipo ya está en la OU destino." -ForegroundColor DarkYellow
        continue
    }

    # ========================================================
    # EJECUTAR MOVIMIENTO
    # ========================================================

    try {

        Move-ADObject `
            -Identity $Computer.DistinguishedName `
            -TargetPath $TargetOU `
            -ErrorAction Stop

        Write-Host ""
        Write-Host "MOVIMIENTO REALIZADO CORRECTAMENTE" -ForegroundColor Green

    }
    catch {

        Write-Host ""
        Write-Host "ERROR AL MOVER EL EQUIPO" -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
    }
}

# ============================================================
# FIN
# ============================================================

Write-Host ""
Write-Host "============================================================" -ForegroundColor DarkGray
Write-Host "Proceso finalizado." -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor DarkGray