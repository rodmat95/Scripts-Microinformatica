<#
    Mover-EquiposAD.ps1
    Version: 1.3
    Editor: Stefanini - Rodrigo Ortiz

    Requisitos:
    Windows Powershell 5.1 / PowerShell 7+
    Active Directory Module for Windows PowerShell
#>

# * ==============================================================================
# * 1. VALIDACIÓN E IMPORTACIÓN RESILIENTE DEL MÓDULO ACTIVE DIRECTORY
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

# * ============================================================
# * 2. CONFIGURACIÓN
# * ============================================================

# * Grupo que deben tener los equipos (excepto Ticketeras y Displays)
$BitlockerGroup = "Bitlocker_Devices_Cloud"

# * ============================================================
# * 3. OUs DESTINO
# * ============================================================

$Laptop_OU = "OU=Laptop,OU=PcOficinaPrincipal,OU=Equipos,OU=MIBANCO,DC=domibco,DC=com,DC=pe"
$OP_OU = "OU=Win10,OU=PcOficinaPrincipal,OU=Equipos,OU=MIBANCO,DC=domibco,DC=com,DC=pe"
$Analista_OU = "OU=Analistas,OU=PcAgencias,OU=Equipos,OU=MIBANCO,DC=domibco,DC=com,DC=pe"
$Cajero_OU = "OU=Cajeros,OU=PcAgencias,OU=Equipos,OU=MIBANCO,DC=domibco,DC=com,DC=pe"
$Jefes_OU = "OU=JefesOficina,OU=PcAgencias,OU=Equipos,OU=MIBANCO,DC=domibco,DC=com,DC=pe"
$Ticketera_OU = "OU=PcTicketeras,OU=Equipos,OU=MIBANCO,DC=domibco,DC=com,DC=pe"

# * ============================================================
# * 4. FUNCIÓN PARA MOSTRAR LA RUTA DE LA OU
# * ============================================================

function ConvertTo-OUPath {
    param (
        [Parameter(Mandatory = $true)]
        [string]$DistinguishedName
    )

    if ([string]::IsNullOrWhiteSpace($DistinguishedName)) {
        return "N/A"
    }

    # * Extraer las OUs del DistinguishedName asegurando siempre una colección
    $partes = @($DistinguishedName -split ',' |
        Where-Object { $_ -like 'OU=*' } |
        ForEach-Object { $_ -replace '^OU=', '' })

    if ($partes.Count -gt 0) {
        [Array]::Reverse($partes)
        return ($partes -join "\")
    }

    # * Si no tiene OUs (ej: equipos recién unidos en CN=Computers)
    if ($DistinguishedName -match 'CN=Computers') {
        return "Computers (Contenedor predeterminado)"
    }

    return "MIBANCO"
}

# * ============================================================
# * 5. VERIFICAR QUE EXISTA EL GRUPO BITLOCKER
# * ============================================================

try {
    $BitlockerGroupObject = Get-ADGroup -Identity $BitlockerGroup -ErrorAction Stop
} catch {
    Write-Host ""
    Write-Host "ERROR: No se encontró el grupo '$BitlockerGroup'." -ForegroundColor Red
    Write-Host "Verifica que el grupo exista en Active Directory." -ForegroundColor Yellow
    return
}

# * ============================================================
# * 6. INGRESAR HOSTNAMES
# * ============================================================

$inputRaw = Read-Host "Escribe los Hostname separados por comas"
$Hostnames = @($inputRaw.Split(",") |
    ForEach-Object {
        $_.Trim().ToUpper()
    } |
    Where-Object {
        $_ -ne ""
    })

# ! Validar que se haya ingresado al menos un Hostname
if ($Hostnames.Count -eq 0) {
    Write-Host "`n[!] No se ingresó ningún Hostname para procesar." -ForegroundColor Yellow
    return
}

# * ============================================================
# * 7. PROCESAR EQUIPOS
# * ============================================================

foreach ($Hostname in $Hostnames) {

    Write-Host ""
    Write-Host "============================================================" -ForegroundColor DarkGray
    Write-Host "Procesando: $Hostname" -ForegroundColor Cyan
    Write-Host "============================================================" -ForegroundColor DarkGray

    # ========================================================
    # DETERMINAR OU DESTINO SEGÚN HOSTNAME
    # ========================================================

    $TargetOU = $null
    $RequiereBitlocker = $true

    switch -Wildcard ($Hostname) {

        # ----------------------------------------------------
        # Laptop (L12*)
        # ----------------------------------------------------
        "L12*" {
            $TargetOU = $Laptop_OU
            break
        }

        # ----------------------------------------------------
        # Ticketeras y Displays: P[Nro Agencia][Cargo][Nro Orden] (TCK, DPL) - Sin BitLocker
        # ----------------------------------------------------
        "P???TCK*" {
            $TargetOU = $Ticketera_OU
            $RequiereBitlocker = $false
            break
        }

        "P???DPL*" {
            $TargetOU = $Ticketera_OU
            $RequiereBitlocker = $false
            break
        }

        # ----------------------------------------------------
        # Analistas: P[Nro Agencia][Cargo][Nro Orden] (ADN, ABS, EBS, EDN, EDR, ECP)
        # ----------------------------------------------------
        "P???ADN*" {
            $TargetOU = $Analista_OU
            break
        }

        "P???ABS*" {
            $TargetOU = $Analista_OU
            break
        }

        "P???EBS*" {
            $TargetOU = $Analista_OU
            break
        }

        "P???EDN*" {
            $TargetOU = $Analista_OU
            break
        }

        "P???EDR*" {
            $TargetOU = $Analista_OU
            break
        }

        "P???ECP*" {
            $TargetOU = $Analista_OU
            break
        }

        # ----------------------------------------------------
        # Cajeros: P[Nro Agencia][Cargo][Nro Orden] (RBS, RP)
        # ----------------------------------------------------
        "P???RBS*" {
            $TargetOU = $Cajero_OU
            break
        }

        "P???RP*" {
            $TargetOU = $Cajero_OU
            break
        }

        # ----------------------------------------------------
        # Jefes: P[Nro Agencia][Cargo][Nro Orden] (JBS, JN, GA)
        # ----------------------------------------------------
        "P???JBS*" {
            $TargetOU = $Jefes_OU
            break
        }

        "P???JN*" {
            $TargetOU = $Jefes_OU
            break
        }

        "P???GA*" {
            $TargetOU = $Jefes_OU
            break
        }

        # ----------------------------------------------------
        # Oficina Principal (P12*)
        # ----------------------------------------------------
        "P12*" {
            $TargetOU = $OP_OU
            break
        }
    }

    # ========================================================
    # BUSCAR EQUIPO EN ACTIVE DIRECTORY
    # ========================================================

    try {
        $Computer = Get-ADComputer `
            -Identity $Hostname `
            -Properties DistinguishedName, MemberOf `
            -ErrorAction Stop
    } catch {
        Write-Host "Equipo no encontrado: $Hostname" -ForegroundColor Red
        continue
    }

    # * ========================================================
    # * VALIDAR Y MOVER A LA OU DESTINO
    # * ========================================================

    if (-not $TargetOU) {
        Write-Host ""
        Write-Host "[!] No existe una regla de OU para: $Hostname" -ForegroundColor Yellow
        Write-Host "Se omitirá el movimiento de OU, procediendo con la validación de BitLocker." -ForegroundColor DarkYellow
    } else {
        $RutaOrigen = ConvertTo-OUPath $Computer.DistinguishedName
        $RutaDestino = ConvertTo-OUPath $TargetOU

        Write-Host ""
        Write-Host "--- Movimiento de OU ---" -ForegroundColor Cyan
        Write-Host "Equipo : $Hostname" -ForegroundColor White
        Write-Host "Origen : $RutaOrigen" -ForegroundColor Yellow
        Write-Host "Destino: $RutaDestino" -ForegroundColor Green

        # * Verificar si ya está en la OU destino
        $OUActual = $Computer.DistinguishedName -replace '^CN=[^,]+,', ''

        if ($OUActual -eq $TargetOU) {
            Write-Host "Estado : El equipo ya está en la OU destino." -ForegroundColor DarkYellow
        } else {
            try {
                Move-ADObject `
                    -Identity $Computer.DistinguishedName `
                    -TargetPath $TargetOU `
                    -ErrorAction Stop

                Write-Host ""
                Write-Host "MOVIMIENTO REALIZADO CORRECTAMENTE" -ForegroundColor Green

                # * Actualizar la información del equipo tras el movimiento para reflejar su nuevo DistinguishedName
                try {
                    $Computer = Get-ADComputer `
                        -Identity $Hostname `
                        -Properties DistinguishedName, MemberOf `
                        -ErrorAction Stop
                } catch {
                    # ! En caso de contingencia en la re-consulta, actualizar el DN manualmente
                    $Computer.DistinguishedName = "CN=$($Computer.Name),$TargetOU"
                }
            } catch {
                Write-Host ""
                Write-Host "ERROR AL MOVER EL EQUIPO" -ForegroundColor Red
                Write-Host $_.Exception.Message -ForegroundColor Red
            }
        }
    }

    # * ========================================================
    # * VALIDAR / AGREGAR GRUPO BITLOCKER
    # * ========================================================

    Write-Host ""
    Write-Host "--- Validación BitLocker ---" -ForegroundColor Cyan

    if (-not $RequiereBitlocker) {
        Write-Host "Estado     : NO APLICA (Ticketeras y Displays no se agregan al grupo BitLocker)." -ForegroundColor DarkCyan
        continue
    }

    $IsBitlockerMember = $false

    if ($Computer.MemberOf) {
        $IsBitlockerMember = $Computer.MemberOf -contains $BitlockerGroupObject.DistinguishedName
    }

    if ($IsBitlockerMember) {
        Write-Host "Miembro de : $BitlockerGroup" -ForegroundColor Green
        Write-Host "Estado     : YA ES MIEMBRO" -ForegroundColor Green
    } else {
        Write-Host "Miembro de : $BitlockerGroup" -ForegroundColor Yellow
        Write-Host "Estado     : NO ES MIEMBRO" -ForegroundColor Yellow
        Write-Host "Acción     : Agregando equipo al grupo..." -ForegroundColor Cyan

        try {
            Add-ADGroupMember `
                -Identity $BitlockerGroup `
                -Members $Computer.DistinguishedName `
                -ErrorAction Stop

            Write-Host "Estado     : AGREGADO CORRECTAMENTE" -ForegroundColor Green
        } catch {
            Write-Host "ERROR      : No se pudo agregar al grupo." -ForegroundColor Red
            Write-Host $_.Exception.Message -ForegroundColor Red
        }
    }
}

# * ============================================================
# * FIN
# * ============================================================

Write-Host ""
Write-Host "============================================================" -ForegroundColor DarkGray
Write-Host "Proceso finalizado." -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor DarkGray