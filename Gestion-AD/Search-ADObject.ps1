<#
    Search-ADObject.ps1
    Version: 1.1
    Utilidad modular e inteligente de consultas y operaciones en Active Directory
    (Usuarios, Agencias y Dispositivos)
#>

[CmdletBinding()]
param (
    [Parameter(Position = 0)]
    [string]$Termino,

    [Parameter()]
    [switch]$Usuario,

    [Parameter()]
    [switch]$Agencia,

    [Parameter()]
    [switch]$Equipo,

    [Parameter()]
    [switch]$Desbloquear,

    [Parameter()]
    [switch]$MoverEquipo,

    [Parameter()]
    [switch]$DesactivarEquipo
)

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

# * ==============================================================================
# * 2. RESOLUCIÓN DINÁMICA DE DOMINIO Y OUs CORPORATIVAS
# * ==============================================================================
$DomainContext = Get-ADDomain
$DomainDN = $DomainContext.DistinguishedName

$OU_Laptop = "OU=Laptop,OU=PcOficinaPrincipal,OU=Equipos,OU=MIBANCO,$DomainDN"
$OU_Win10 = "OU=Win10,OU=PcOficinaPrincipal,OU=Equipos,OU=MIBANCO,$DomainDN"
$OU_Analistas = "OU=Analistas,OU=PcAgencias,OU=Equipos,OU=MIBANCO,$DomainDN"
$OU_Cajeros = "OU=Cajeros,OU=PcAgencias,OU=Equipos,OU=MIBANCO,$DomainDN"
$OU_Jefes = "OU=JefesOficina,OU=PcAgencias,OU=Equipos,OU=MIBANCO,$DomainDN"
$OU_Desactivados = "OU=Desactivados,OU=Incidencias,OU=Equipos,OU=MIBANCO,$DomainDN"

# * ==============================================================================
# * 3. FUNCIONES AUXILIARES DE FORMATEO Y RESOLUCIÓN
# * ==============================================================================

function ConvertTo-FriendlyOUPath {
    param (
        [string]$DistinguishedName
    )
    if ([string]::IsNullOrWhiteSpace($DistinguishedName)) {
        return "N/A"
    }

    $partes = $DistinguishedName -split ',' |
    Where-Object { $_ -like 'OU=*' } |
    ForEach-Object { $_ -replace '^OU=', '' }

    [Array]::Reverse($partes)
    if ($partes.Count -gt 0) {
        return ($partes -join '\')
    }
    return "Raíz del Dominio"
}

function ConvertTo-CommercialOSName {
    param (
        [string]$OperatingSystem,
        [string]$OperatingSystemVersion
    )

    if ([string]::IsNullOrWhiteSpace($OperatingSystem) -and [string]::IsNullOrWhiteSpace($OperatingSystemVersion)) {
        return "Desconocido"
    }

    $compilacion = ""
    $release = ""
    if ($OperatingSystemVersion -match '(?:\d+\.){2}(\d+)(?:\.(\d+))?') {
        $buildNum = [int]$matches[1]
        $subBuild = if ($matches[2]) { ".$($matches[2])" } else { "" }
        $compilacion = "$buildNum$subBuild"

        # * Mapeo de versión comercial según número de compilación de Windows
        switch ($buildNum) {
            26100 { $release = "24H2"; break }
            22631 { $release = "23H2"; break }
            22621 { $release = "22H2"; break }
            22000 { $release = "21H2"; break }
            19045 { $release = "22H2"; break }
            19044 { $release = "21H2"; break }
            19043 { $release = "21H1"; break }
            19042 { $release = "20H2"; break }
            19041 { $release = "2004"; break }
            17763 { $release = "1809 / Server 2019"; break }
            14393 { $release = "1607 / Server 2016"; break }
            20348 { $release = "Server 2022"; break }
            default { $release = ""; break }
        }
    } else {
        $compilacion = $OperatingSystemVersion
    }

    $baseName = if ($OperatingSystem) { $OperatingSystem } else { "Windows" }

    # Detectar Windows 11 por número de compilación si Active Directory solo indica Windows 10
    if ($baseName -match 'Windows 10' -and $OperatingSystemVersion -match '(?:\d+\.){2}(\d+)') {
        if ([int]$matches[1] -ge 22000) {
            $baseName = $baseName -replace 'Windows 10', 'Windows 11'
        }
    }

    $resultado = if ($release) { "$baseName $release" } else { $baseName }
    if ($compilacion) {
        $resultado = "$resultado ($compilacion)"
    }

    return $resultado
}

function Get-ExpectedComputerOU {
    param (
        [string]$Hostname
    )
    if ([string]::IsNullOrWhiteSpace($Hostname)) {
        return $null
    }

    $h = $Hostname.ToUpper()

    # * Laptops (prefijo L)
    if ($h -like "L*") {
        return $OU_Laptop
    }

    # * PC Oficina Principal (prefijo P12)
    if ($h -like "P12*") {
        return $OU_Win10
    }

    # * PCs Agencias: Jefes de Oficina (JBS, JN, GA)
    if ($h -match 'P\d{3}(JBS|JN|GA)') {
        return $OU_Jefes
    }

    # * PCs Agencias: Cajeros (RBS, RP)
    if ($h -match 'P\d{3}(RBS|RP)') {
        return $OU_Cajeros
    }

    # * PCs Agencias: Analistas y otros
    if ($h -match 'P\d{3}(ADN|ABS|EBS|EDN|EDR|ECP)') {
        return $OU_Analistas
    }

    # * Cualquier otra PC de agencia con 3 dígitos (P###...)
    if ($h -match '^P\d{3}') {
        return $OU_Analistas
    }

    return $null
}

function Get-ObjectCreatorName {
    param (
        [string]$DistinguishedName
    )
    if ([string]::IsNullOrWhiteSpace($DistinguishedName)) {
        return "Desconocido"
    }

    try {
        $acl = Get-Acl -Path "AD:\$DistinguishedName" -ErrorAction Stop
        $owner = $acl.Owner
        if (-not $owner) {
            return "Desconocido"
        }

        $sam = if ($owner.Contains('\')) { $owner.Split('\')[1] } else { $owner }
        $userObj = Get-ADUser -Filter "SamAccountName -eq '$sam'" -Properties DisplayName -ErrorAction SilentlyContinue
        if ($userObj -and $userObj.DisplayName) {
            return "$($userObj.DisplayName) ($sam)"
        }
        return $owner
    } catch {
        return "No disponible"
    }
}

# * ==============================================================================
# * 4. MÓDULO INTELIGENTE DE USUARIOS (Find-ADUser)
# * ==============================================================================

function Show-ADUserDetails {
    param (
        [Parameter(Mandatory = $true)]
        $User
    )

    $props = @(
        'sAMAccountName', 'displayName', 'title', 'physicalDeliveryOfficeName',
        'department', 'division', 'company', 'mail', 'mobile', 'telephoneNumber',
        'LockedOut', 'Enabled', 'msDS-UserPasswordExpiryTimeComputed',
        'PasswordNeverExpires', 'AccountExpirationDate', 'whenCreated',
        'whenChanged', 'lastLogonDate', 'DistinguishedName'
    )

    # Recargar propiedades completas si el objeto vino de una búsqueda rápida
    $u = Get-ADUser -Identity $User.DistinguishedName -Properties $props -ErrorAction SilentlyContinue
    if (-not $u) {
        $u = $User
    }

    # * Cálculo de vencimiento de contraseña
    $pwdExpires = "No disponible"
    if ($u.PasswordNeverExpires) {
        $pwdExpires = "Nunca vence"
    } elseif ($u.'msDS-UserPasswordExpiryTimeComputed') {
        $fileTime = $u.'msDS-UserPasswordExpiryTimeComputed'
        if ($fileTime -eq 0x7FFFFFFFFFFFFFFF -or $fileTime -eq 0) {
            $pwdExpires = "Nunca vence"
        } else {
            try {
                $pwdExpires = ([DateTime]::FromFileTime($fileTime)).ToString("dd/MM/yyyy HH:mm:ss")
            } catch {
                $pwdExpires = "Indefinida"
            }
        }
    }

    # * Cálculo de vencimiento de cuenta
    $acctExpires = "Nunca vence"
    if ($u.AccountExpirationDate) {
        $acctExpires = $u.AccountExpirationDate.ToString("dd/MM/yyyy HH:mm:ss")
    }

    $tel = if ($u.mobile) { $u.mobile } elseif ($u.telephoneNumber) { $u.telephoneNumber } else { "No registrado" }
    $divDept = if ($u.division) { $u.division } elseif ($u.department) { $u.department } else { "No registrado" }
    $oficina = if ($u.physicalDeliveryOfficeName) { $u.physicalDeliveryOfficeName } else { "No registrado" }
    $cargo = if ($u.title) { $u.title } else { "No registrado" }
    $organizacion = if ($u.company) { $u.company } else { "No registrado" }
    $correo = if ($u.mail) { $u.mail } else { "No registrado" }
    $creado = if ($u.whenCreated) { $u.whenCreated.ToString("dd/MM/yyyy HH:mm:ss") } else { "N/A" }
    $modificado = if ($u.whenChanged) { $u.whenChanged.ToString("dd/MM/yyyy HH:mm:ss") } else { "N/A" }
    $ultimoLogon = if ($u.lastLogonDate) { $u.lastLogonDate.ToString("dd/MM/yyyy HH:mm:ss") } else { "Sin registro" }

    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "                      FICHA DE DATOS DEL USUARIO                      " -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host ("  Matrícula           : {0}" -f $u.sAMAccountName) -ForegroundColor White
    Write-Host ("  Nombre Completo     : {0}" -f $u.displayName) -ForegroundColor White
    Write-Host ("  Cargo               : {0}" -f $cargo)
    Write-Host ("  Oficina             : {0}" -f $oficina)
    #Write-Host ("  Departamento        : {0}" -f $divDept)
    Write-Host ("  Organización        : {0}" -f $organizacion)
    Write-Host ("  Correo Electrónico  : {0}" -f $correo)
    Write-Host ("  Teléfono            : {0}" -f $tel)
    
    # Estados con color destacado
    Write-Host "  Estado Bloqueo      : " -NoNewline
    if ($u.LockedOut) {
        Write-Host "BLOQUEADO" -ForegroundColor Red
    } else {
        Write-Host "No Bloqueado" -ForegroundColor Green
    }

    Write-Host "  Estado de Cuenta    : " -NoNewline
    if ($u.Enabled) {
        Write-Host "HABILITADO" -ForegroundColor Green
    } else {
        Write-Host "DESHABILITADO" -ForegroundColor Red
    }
    
    Write-Host ("  Vence Contraseña    : {0}" -f $pwdExpires)
    Write-Host ("  Vence Cuenta        : {0}" -f $acctExpires)
    Write-Host ("  Ubicación Actual OU : {0}" -f (ConvertTo-FriendlyOUPath -DistinguishedName $u.DistinguishedName)) -ForegroundColor DarkGray
    Write-Host ("  Fecha de Creación   : {0}" -f $creado)
    Write-Host ("  Última Modificación : {0}" -f $modificado)
    #Write-Host ("  Último Logon        : {0}" -f $ultimoLogon)
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Find-ADUser {
    param (
        [string]$Criterio
    )

    if ([string]::IsNullOrWhiteSpace($Criterio)) {
        $Criterio = Read-Host "Ingresa Matrícula, Nombre, Correo o Iniciales"
    }

    $criterioLimpio = $Criterio.Trim()
    if ([string]::IsNullOrWhiteSpace($criterioLimpio)) {
        Write-Host "[!] No se especificó ningún criterio de búsqueda." -ForegroundColor Yellow
        return $null
    }

    Write-Host "`n[*] Buscando usuario en Active Directory: '$criterioLimpio'..." -ForegroundColor Gray

    # * Fase 1: Búsqueda exacta (SamAccountName, DisplayName, Name, Initials, mail)
    $filtroExacto = "SamAccountName -eq '$criterioLimpio' -or DisplayName -eq '$criterioLimpio' -or Name -eq '$criterioLimpio' -or Initials -eq '$criterioLimpio' -or mail -eq '$criterioLimpio'"
    $usuarios = @(Get-ADUser -Filter $filtroExacto -Properties DisplayName, sAMAccountName -ErrorAction SilentlyContinue)

    # * Fase 2: Si no hubo coincidencia exacta, ejecutar búsqueda parcial
    if ($usuarios.Count -eq 0) {
        $criterioEscapado = $criterioLimpio.Replace("'", "''")
        $filtroParcial = "SamAccountName -like '*$criterioEscapado*' -or DisplayName -like '*$criterioEscapado*' -or Name -like '*$criterioEscapado*'"
        $usuarios = @(Get-ADUser -Filter $filtroParcial -Properties DisplayName, sAMAccountName -ErrorAction SilentlyContinue)
    }

    # * Evaluación de resultados
    if ($usuarios.Count -eq 0) {
        Write-Host "[!] No se encontraron usuarios con el término ingresado." -ForegroundColor Yellow
        return $null
    }

    if ($usuarios.Count -eq 1) {
        Show-ADUserDetails -User $usuarios[0]
        return $usuarios[0]
    }

    # * Coincidencias múltiples: Mostrar tabla de selección
    Write-Host "`n[+] Se encontraron $($usuarios.Count) coincidencias:" -ForegroundColor Cyan
    Write-Host ("{0,-5} | {1,-15} | {2}" -f "ÍNDICE", "MATRÍCULA", "NOMBRE COMPLETO") -ForegroundColor Yellow
    Write-Host ("-" * 60) -ForegroundColor DarkGray

    for ($i = 0; $i -lt $usuarios.Count; $i++) {
        Write-Host ("[{0,3}] | {1,-15} | {2}" -f ($i + 1), $usuarios[$i].sAMAccountName, $usuarios[$i].displayName)
    }
    Write-Host ("-" * 60) -ForegroundColor DarkGray

    while ($true) {
        $seleccion = Read-Host "`nIngresa el índice del usuario deseado (1-$($usuarios.Count)) o '0' para cancelar"
        if ($seleccion -eq '0') {
            Write-Host "[*] Selección cancelada." -ForegroundColor Yellow
            return $null
        }

        if ($seleccion -match '^\d+$' -and [int]$seleccion -ge 1 -and [int]$seleccion -le $usuarios.Count) {
            $elegido = $usuarios[[int]$seleccion - 1]
            Show-ADUserDetails -User $elegido
            return $elegido
        }

        Write-Host "[!] Opción no válida. Ingresa un número entre 1 y $($usuarios.Count)." -ForegroundColor Red
    }
}

function Find-ADUserByAgency {
    param (
        [string]$Criterio
    )

    if ([string]::IsNullOrWhiteSpace($Criterio)) {
        $Criterio = Read-Host "Ingresa N° de Agencia (ej: 189, 024) o Nombre (ej: Piura, BN)"
    }

    $criterioLimpio = $Criterio.Trim().Trim('()')
    if ([string]::IsNullOrWhiteSpace($criterioLimpio)) {
        Write-Host "[!] No se especificó ningún criterio de agencia." -ForegroundColor Yellow
        return $null
    }

    $esNumero = $criterioLimpio -match '^\d+$'
    $codigoAgencia = $null

    if ($esNumero) {
        # * En MiBanco las agencias siempre tienen 3 dígitos; se normaliza con ceros a la izquierda (ej: 1 -> 001, 24 -> 024)
        $codigoAgencia = $criterioLimpio.PadLeft(3, '0')
        if ($criterioLimpio -ne $codigoAgencia) {
            Write-Host "`n[*] Código ingresado '$criterioLimpio' normalizado a 3 dígitos: '$codigoAgencia'." -ForegroundColor DarkCyan
        }
        Write-Host "[*] Buscando usuarios de la agencia '$codigoAgencia' en Active Directory..." -ForegroundColor Gray
        $filtro = "physicalDeliveryOfficeName -like '*$codigoAgencia*'"
    } else {
        # * Búsqueda textual inteligente con comodín *Nombre* para coincidencias parciales (ej: Piura, BN)
        $terminoBusqueda = $criterioLimpio.Trim('*')
        $criterioEscapado = $terminoBusqueda.Replace("'", "''")
        Write-Host "`n[*] Buscando agencias que coincidan con '*$terminoBusqueda*' en Active Directory..." -ForegroundColor Gray
        $filtro = "physicalDeliveryOfficeName -like '*$criterioEscapado*'"
    }

    $props = @(
        'sAMAccountName', 'displayName', 'title', 'physicalDeliveryOfficeName',
        'Enabled', 'LockedOut', 'mail', 'telephoneNumber', 'mobile', 'DistinguishedName'
    )

    $usuarios = @(Get-ADUser -Filter $filtro -Properties $props -ErrorAction SilentlyContinue)

    # * Si es búsqueda numérica, filtrar estrictamente por el código de 3 dígitos entre paréntesis "(001)"
    if ($esNumero -and $usuarios.Count -gt 0) {
        $patronRegex = "\($codigoAgencia\)"
        $coincidentesExactos = @($usuarios | Where-Object { $_.physicalDeliveryOfficeName -match $patronRegex })
        if ($coincidentesExactos.Count -gt 0) {
            $usuarios = $coincidentesExactos
        } else {
            # ! En caso de que la agencia esté registrada sin paréntesis en AD, validar con límites de palabra
            $usuarios = @($usuarios | Where-Object { $_.physicalDeliveryOfficeName -match "\b$codigoAgencia\b" })
        }
    }

    $criterioReporte = if ($esNumero) { $codigoAgencia } else { $terminoBusqueda }

    if ($usuarios.Count -eq 0) {
        Write-Host "[!] No se encontraron usuarios para la agencia ingresada ('$criterioReporte')." -ForegroundColor Yellow
        return $null
    }

    # * Detectar agencias únicas encontradas
    $agencias = @($usuarios | ForEach-Object { $_.physicalDeliveryOfficeName } | Select-Object -Unique | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Sort-Object)
    $agenciasAMostrar = $agencias

    # * Si hay más de una agencia coincidente (ej: Piura y Piura Matriz, o múltiples BN)
    if ($agencias.Count -gt 1) {
        Write-Host ""
        Write-Host "==========================================================================================================" -ForegroundColor Cyan
        Write-Host ("  BÚSQUEDA INTELIGENTE: Se encontraron {0} agencias con '{1}' ({2} usuarios en total)" -f $agencias.Count, $criterioReporte, $usuarios.Count) -ForegroundColor Yellow
        Write-Host "==========================================================================================================" -ForegroundColor Cyan
        for ($a = 0; $a -lt $agencias.Count; $a++) {
            $cant = @($usuarios | Where-Object { $_.physicalDeliveryOfficeName -eq $agencias[$a] }).Count
            Write-Host ("  [{0}] {1} ({2} usuarios)" -f ($a + 1), $agencias[$a], $cant) -ForegroundColor Cyan
        }

        Write-Host ""
        $selAg = Read-Host "Ingresa el N° de agencia para ver solo esa (1-$($agencias.Count)) o presiona Enter para ver TODAS"
        if ($selAg -match '^\d+$' -and [int]$selAg -ge 1 -and [int]$selAg -le $agencias.Count) {
            $agenciasAMostrar = @($agencias[[int]$selAg - 1])
        }
    }

    # * Lista acumulada de usuarios presentados con numeración continua
    $usuariosPresentados = @()
    $indiceGlobal = 1

    foreach ($agenciaActual in $agenciasAMostrar) {
        # * Filtrar usuarios de esta agencia y ordenar por Cargo (title) y luego por Nombre
        $usuariosAgencia = @($usuarios | Where-Object { $_.physicalDeliveryOfficeName -eq $agenciaActual } |
            Sort-Object -Property @{ Expression = { if ([string]::IsNullOrWhiteSpace($_.title)) { "ZZZ" } else { $_.title } } }, displayName)

        Write-Host ""
        Write-Host "==========================================================================================================" -ForegroundColor Cyan
        Write-Host ("  AGENCIA: {0}" -f $agenciaActual) -ForegroundColor Yellow
        Write-Host ("  Total de personal: {0} (Ordenados por Cargo)" -f $usuariosAgencia.Count) -ForegroundColor White
        Write-Host "==========================================================================================================" -ForegroundColor Cyan
        Write-Host ("{0,-4} | {1,-34} | {2,-12} | {3,-34} | {4}" -f "N°", "CARGO", "MATRÍCULA", "NOMBRE COMPLETO", "ESTADO") -ForegroundColor Yellow
        Write-Host ("-" * 106) -ForegroundColor DarkGray

        foreach ($u in $usuariosAgencia) {
            $cargo = if ($u.title) { $u.title } else { "No registrado" }
            $cargoFormateado = if ($cargo.Length -gt 34) { $cargo.Substring(0, 31) + "..." } else { $cargo }

            $nombre = if ($u.displayName) { $u.displayName } else { $u.sAMAccountName }
            $nombreFormateado = if ($nombre.Length -gt 34) { $nombre.Substring(0, 31) + "..." } else { $nombre }

            Write-Host ("[{0,2}] | {1,-34} | {2,-12} | {3,-34} | " -f $indiceGlobal, $cargoFormateado, $u.sAMAccountName, $nombreFormateado) -NoNewline

            if (-not $u.Enabled) {
                Write-Host "DESHABILITADO" -ForegroundColor Red
            } elseif ($u.LockedOut) {
                Write-Host "BLOQUEADO" -ForegroundColor Red
            } else {
                Write-Host "Activo" -ForegroundColor Green
            }

            $usuariosPresentados += $u
            $indiceGlobal++
        }
        Write-Host ("-" * 106) -ForegroundColor DarkGray
    }

    # * Opción interactiva para consultar la ficha completa de cualquier usuario de la lista
    if ($usuariosPresentados.Count -gt 0) {
        Write-Host ""
        $seleccion = Read-Host "Ingresa el N° de usuario para ver su ficha completa (1-$($usuariosPresentados.Count)) o Enter para continuar"
        if ($seleccion -match '^\d+$' -and [int]$seleccion -ge 1 -and [int]$seleccion -le $usuariosPresentados.Count) {
            $elegido = $usuariosPresentados[[int]$seleccion - 1]
            Show-ADUserDetails -User $elegido
            return $elegido
        }
    }

    return $usuariosPresentados
}

# * ==============================================================================
# * 5. DESBLOQUEO SEGURO DE USUARIO (Unlock-ADUser)
# * ==============================================================================

function Unlock-ADUser {
    param (
        [string]$Criterio
    )

    Write-Host "`n======================================================================" -ForegroundColor Cyan
    Write-Host "                    DESBLOQUEO SEGURO DE USUARIO                      " -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan

    $user = Find-ADUser -Criterio $Criterio
    if (-not $user) {
        return
    }

    # Recargar estado de bloqueo
    $uActual = Get-ADUser -Identity $user.DistinguishedName -Properties LockedOut, Enabled
    if (-not $uActual.LockedOut) {
        Write-Host "[*] El usuario '$($uActual.sAMAccountName)' NO se encuentra bloqueado actualmente." -ForegroundColor Green
        return
    }

    # ! Advertencia de seguridad: solo se desbloquea, no se habilita
    Write-Host "`n[!] La cuenta '$($uActual.sAMAccountName)' está BLOQUEADA." -ForegroundColor Yellow
    $confirmar = Read-Host "¿Deseas desbloquear esta cuenta ahora? (S/N)"
    if ($confirmar -notmatch '^[sS]') {
        Write-Host "[*] Operación de desbloqueo cancelada por el usuario." -ForegroundColor Gray
        return
    }

    try {
        # * Desbloqueo estricto: nunca se llama a Enable-ADAccount
        Unlock-ADAccount -Identity $uActual.DistinguishedName -ErrorAction Stop
        Write-Host "[OK] Usuario '$($uActual.sAMAccountName)' desbloqueado exitosamente." -ForegroundColor Green
    } catch {
        Write-Host "[!] Error al desbloquear el usuario: $($_.Exception.Message)" -ForegroundColor Red
    }
}

# * ==============================================================================
# * 6. MÓDULO INTELIGENTE DE DISPOSITIVOS (Find-ADComputer)
# * ==============================================================================

function Show-ADComputerDetails {
    param (
        [Parameter(Mandatory = $true)]
        $Computer
    )

    $props = @(
        'Name', 'Description', 'Enabled', 'OperatingSystem',
        'OperatingSystemVersion', 'DistinguishedName', 'whenCreated', 'whenChanged'
    )

    $c = Get-ADComputer -Identity $Computer.DistinguishedName -Properties $props -ErrorAction SilentlyContinue
    if (-not $c) {
        $c = $Computer
    }

    $creador = Get-ObjectCreatorName -DistinguishedName $c.DistinguishedName
    $soComercial = ConvertTo-CommercialOSName -OperatingSystem $c.OperatingSystem -OperatingSystemVersion $c.OperatingSystemVersion
    $serie = if ($c.Description) { $c.Description } else { "No registrada" }
    $ouLegible = ConvertTo-FriendlyOUPath -DistinguishedName $c.DistinguishedName
    $creado = if ($c.whenCreated) { $c.whenCreated.ToString("dd/MM/yyyy HH:mm:ss") } else { "N/A" }
    $modificado = if ($c.whenChanged) { $c.whenChanged.ToString("dd/MM/yyyy HH:mm:ss") } else { "N/A" }

    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host "                    FICHA TÉCNICA DEL DISPOSITIVO                     " -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host ("  Hostname            : {0}" -f $c.Name) -ForegroundColor White
    Write-Host ("  Serie               : {0}" -f $serie) -ForegroundColor White
    
    Write-Host "  Estado de Cuenta    : " -NoNewline
    if ($c.Enabled) {
        Write-Host "HABILITADO" -ForegroundColor Green
    } else {
        Write-Host "DESHABILITADO" -ForegroundColor Red
    }
    
    Write-Host ("  Subido por          : {0}" -f $creador)
    Write-Host ("  Ubicación Actual OU : {0}" -f $ouLegible)
    Write-Host ("  Sistema Operativo   : {0}" -f $soComercial)
    Write-Host ("  Fecha de Creación   : {0}" -f $creado)
    Write-Host ("  Última Modificación : {0}" -f $modificado)
    Write-Host "======================================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Find-ADComputer {
    param (
        [string]$Criterio
    )

    if ([string]::IsNullOrWhiteSpace($Criterio)) {
        $Criterio = Read-Host "Ingresa Hostname, Serie/Descripción o DistinguishedName"
    }

    $criterioLimpio = $Criterio.Trim()
    if ([string]::IsNullOrWhiteSpace($criterioLimpio)) {
        Write-Host "[!] No se especificó ningún identificador de equipo." -ForegroundColor Yellow
        return $null
    }

    Write-Host "`n[*] Buscando equipo en Active Directory: '$criterioLimpio'..." -ForegroundColor Gray

    $equipos = @()

    # * Comprobación si es DistinguishedName directo
    if ($criterioLimpio -like "CN=*,*") {
        try {
            $eqDN = Get-ADComputer -Identity $criterioLimpio -Properties Description, Enabled -ErrorAction Stop
            if ($eqDN) {
                $equipos = @($eqDN)
            }
        } catch {
            $equipos = @()
        }
    }

    # * Fase 1: Búsqueda exacta por Name o Description
    if ($equipos.Count -eq 0) {
        $filtroExacto = "Name -eq '$criterioLimpio' -or Description -eq '$criterioLimpio'"
        $equipos = @(Get-ADComputer -Filter $filtroExacto -Properties Description, Enabled -ErrorAction SilentlyContinue)
    }

    # * Fase 2: Búsqueda parcial por Name o Description
    if ($equipos.Count -eq 0) {
        $criterioEscapado = $criterioLimpio.Replace("'", "''")
        $filtroParcial = "Name -like '*$criterioEscapado*' -or Description -like '*$criterioEscapado*'"
        $equipos = @(Get-ADComputer -Filter $filtroParcial -Properties Description, Enabled -ErrorAction SilentlyContinue)
    }

    # * Evaluación de resultados
    if ($equipos.Count -eq 0) {
        Write-Host "[!] No se encontraron equipos con el identificador ingresado." -ForegroundColor Yellow
        return $null
    }

    if ($equipos.Count -eq 1) {
        Show-ADComputerDetails -Computer $equipos[0]
        return $equipos[0]
    }

    # * Coincidencias múltiples: Mostrar tabla compacta (Hostname y Serie)
    Write-Host "`n[+] Se encontraron $($equipos.Count) equipos coincidentes:" -ForegroundColor Cyan
    Write-Host ("{0,-5} | {1,-18} | {2}" -f "ÍNDICE", "HOSTNAME", "SERIE / DESCRIPCIÓN") -ForegroundColor Yellow
    Write-Host ("-" * 50) -ForegroundColor DarkGray

    for ($i = 0; $i -lt $equipos.Count; $i++) {
        $serie = if ($equipos[$i].Description) { $equipos[$i].Description } else { "No registrada" }
        Write-Host ("[{0,3}] | {1,-18} | {2}" -f ($i + 1), $equipos[$i].Name, $serie)
    }
    Write-Host ("-" * 50) -ForegroundColor DarkGray

    while ($true) {
        $seleccion = Read-Host "`nIngresa el índice del equipo deseado (1-$($equipos.Count)) o '0' para cancelar"
        if ($seleccion -eq '0') {
            Write-Host "[*] Selección cancelada." -ForegroundColor Yellow
            return $null
        }

        if ($seleccion -match '^\d+$' -and [int]$seleccion -ge 1 -and [int]$seleccion -le $equipos.Count) {
            $elegido = $equipos[[int]$seleccion - 1]
            Show-ADComputerDetails -Computer $elegido
            return $elegido
        }

        Write-Host "[!] Opción no válida. Ingresa un número entre 1 y $($equipos.Count)." -ForegroundColor Red
    }
}

# * ==============================================================================
# * 7. MOVER DISPOSITIVO A OU CORRESPONDIENTE (Move-ADComputer)
# * ==============================================================================

function Move-ADComputer {
    param (
        [string]$Criterio
    )

    Write-Host "`n======================================================================" -ForegroundColor Cyan
    Write-Host "                MOVER EQUIPO A SU OU CORRESPONDIENTE                  " -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan

    $computer = Find-ADComputer -Criterio $Criterio
    if (-not $computer) {
        return
    }

    # Obtener OU esperada según el estándar de nomenclatura
    $targetOU = Get-ExpectedComputerOU -Hostname $computer.Name
    if (-not $targetOU) {
        Write-Host "`n[!] No se pudo determinar automáticamente la OU esperada para '$($computer.Name)'." -ForegroundColor Yellow
        Write-Host "    Verifica si cumple con la nomenclatura corporativa (L12*, P12*, P###*)." -ForegroundColor DarkGray
        return
    }

    # Verificar si ya se encuentra en la OU esperada
    $currentDN = $computer.DistinguishedName
    if ($currentDN -like "*,$targetOU") {
        Write-Host "`n[+] El equipo '$($computer.Name)' YA se encuentra en su OU correspondiente:" -ForegroundColor Green
        Write-Host "    $targetOU" -ForegroundColor DarkGray
    } else {
        Write-Host "`n[*] OU Actual   : $(ConvertTo-FriendlyOUPath -DistinguishedName $currentDN)" -ForegroundColor DarkGray
        Write-Host "[*] OU Destino  : $(ConvertTo-FriendlyOUPath -DistinguishedName $targetOU)" -ForegroundColor Cyan

        $confirmar = Read-Host "¿Confirmas mover el equipo a la OU de destino? (S/N)"
        if ($confirmar -notmatch '^[sS]') {
            Write-Host "[*] Operación de movimiento cancelada." -ForegroundColor Gray
            return
        }

        try {
            Move-ADObject -Identity $currentDN -TargetPath $targetOU -ErrorAction Stop
            Write-Host "[OK] Equipo '$($computer.Name)' movido exitosamente a:" -ForegroundColor Green
            Write-Host "     $targetOU" -ForegroundColor Green
        } catch {
            Write-Host "[!] Error al mover el equipo: $($_.Exception.Message)" -ForegroundColor Red
            return
        }
    }

    # * Revalidar y habilitar si está deshabilitado
    $compActualizado = Get-ADComputer -Identity $computer.Name -Properties Enabled -ErrorAction SilentlyContinue
    if ($compActualizado -and (-not $compActualizado.Enabled)) {
        Write-Host "`n[*] El equipo se encuentra DESHABILITADO. Procediendo a habilitarlo..." -ForegroundColor Yellow
        try {
            Set-ADComputer -Identity $computer.Name -Enabled $true -ErrorAction Stop
            Write-Host "[OK] Equipo '$($computer.Name)' ha sido HABILITADO correctamente." -ForegroundColor Green
        } catch {
            Write-Host "[!] No se pudo habilitar el equipo: $($_.Exception.Message)" -ForegroundColor Red
        }
    }
}

# * ==============================================================================
# * 8. DESACTIVAR DISPOSITIVO (Disable-ADComputer)
# * ==============================================================================

function Disable-ADComputer {
    param (
        [string]$Criterio
    )

    Write-Host "`n======================================================================" -ForegroundColor Cyan
    Write-Host "                 DESACTIVAR Y MOVER DISPOSITIVO                       " -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Cyan

    $computer = Find-ADComputer -Criterio $Criterio
    if (-not $computer) {
        return
    }

    Write-Host "`n[!] ATENCIÓN: Esta acción deshabilitará la cuenta del equipo y lo moverá a la OU:" -ForegroundColor Yellow
    Write-Host "    $OU_Desactivados" -ForegroundColor DarkGray

    $confirmar = Read-Host "¿Estás seguro de desactivar el equipo '$($computer.Name)'? (S/N)"
    if ($confirmar -notmatch '^[sS]') {
        Write-Host "[*] Operación cancelada por el usuario." -ForegroundColor Gray
        return
    }

    # 1. Deshabilitar cuenta del equipo
    try {
        Set-ADComputer -Identity $computer.DistinguishedName -Enabled $false -ErrorAction Stop
        Write-Host "[OK] Cuenta del equipo '$($computer.Name)' DESHABILITADA." -ForegroundColor Green
    } catch {
        Write-Host "[!] Error al deshabilitar el equipo: $($_.Exception.Message)" -ForegroundColor Red
        return
    }

    # 2. Mover a la OU de Desactivados
    try {
        Move-ADObject -Identity $computer.DistinguishedName -TargetPath $OU_Desactivados -ErrorAction Stop
        Write-Host "[OK] Equipo movido exitosamente a la OU de Desactivados." -ForegroundColor Green
    } catch {
        Write-Host "[!] Error al mover a la OU Desactivados: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "    Verifica que la OU 'OU=Desactivados,OU=Incidencias,OU=Equipos,OU=MIBANCO' exista en AD." -ForegroundColor Yellow
    }
}

# * ==============================================================================
# * 9. MENÚ INTERACTIVO PRINCIPAL
# * ==============================================================================

function Show-MainMenu {
    while ($true) {
        Write-Host ""
        Write-Host "======================================================================" -ForegroundColor Cyan
        Write-Host "           HERRAMIENTAS INTELIGENTES DE ACTIVE DIRECTORY              " -ForegroundColor Yellow
        Write-Host "======================================================================" -ForegroundColor Cyan
        Write-Host "  [1] Consultar Usuario    (Matrícula, Nombre, Correo)"
        Write-Host "  [2] Desbloquear Usuario  (Solo desbloqueo de cuenta)"
        Write-Host "  [3] Consultar Equipo     (Hostname, Serie)"
        Write-Host "  [4] Mover Equipo a OU    (Auto-Habilita si está inactivo)"
        Write-Host "  [5] Desactivar Equipo    (Deshabilita y mueve a Desactivados)"
        Write-Host "  [6] Buscar por Agencia   (Búsqueda por N° o Nombre de Agencia)"
        Write-Host "  [0] Salir"
        Write-Host "======================================================================" -ForegroundColor Cyan

        $opcion = Read-Host "Selecciona una opción [0-6]"

        switch ($opcion) {
            '1' { $null = Find-ADUser; break }
            '2' { Unlock-ADUser; break }
            '3' { $null = Find-ADComputer; break }
            '4' { Move-ADComputer; break }
            '5' { Disable-ADComputer; break }
            '6' { $null = Find-ADUserByAgency; break }
            '0' {
                Write-Host "`nSaliendo del programa. ¡Hasta pronto!`n" -ForegroundColor Green
                return
            }
            default {
                Write-Host "[!] Opción inválida. Elige un número del 0 al 6." -ForegroundColor Red
                continue
            }
        }

        # * Preguntar si desea volver al menú principal o finalizar
        Write-Host ""
        $volver = Read-Host "¿Deseas volver al menú principal? [S]í / [N]o para salir"
        if ($volver.Trim() -notmatch '^[sS]') {
            Write-Host "`nSesión finalizada. ¡Hasta pronto!`n" -ForegroundColor Green
            return
        }
    }
}

# * ==============================================================================
# * 10. ENTRADA PRINCIPAL / CONTROLADOR DE PARÁMETROS
# * ==============================================================================

if ($Usuario) {
    $null = Find-ADUser -Criterio $Termino
} elseif ($Agencia) {
    $null = Find-ADUserByAgency -Criterio $Termino
} elseif ($Desbloquear) {
    Unlock-ADUser -Criterio $Termino
} elseif ($Equipo) {
    $null = Find-ADComputer -Criterio $Termino
} elseif ($MoverEquipo) {
    Move-ADComputer -Criterio $Termino
} elseif ($DesactivarEquipo) {
    Disable-ADComputer -Criterio $Termino
} elseif (-not [string]::IsNullOrWhiteSpace($Termino)) {
    # * Si solo se pasó un término sin switches, intentar buscar usuario y si no equipo
    $resUser = Find-ADUser -Criterio $Termino
    if (-not $resUser) {
        $null = Find-ADComputer -Criterio $Termino
    }
} else {
    Show-MainMenu
}