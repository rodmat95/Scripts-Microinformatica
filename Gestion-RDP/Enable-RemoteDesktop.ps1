<#
    Enable-RemoteDesktop.ps1
    Version: 2.0
    Aprovisionamiento y configuración integral de Escritorio Remoto (RDP)
    Ámbito: Local (Ejecución durante fase de preparación de equipos)

    Requisitos:
    - Privilegios de Administrador local
    - Windows 10/11 Pro/Enterprise o Windows Server
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    # * Lista opcional de usuarios/grupos (locales o de dominio) a agregar al grupo "Remote Desktop Users"
    [Parameter(Position = 0)]
    [string[]]$Users,

    # * Conmutador para desactivar NLA (Network Level Authentication) si se requiere compatibilidad legada
    [Parameter()]
    [switch]$DisableNLA
)

# * ==============================================================================
# * 1. VALIDACIÓN DE PRIVILEGIOS DE ADMINISTRADOR
# * ==============================================================================
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "`n[ERROR FATAL] Este script debe ejecutarse con privilegios elevados de Administrador.`n" -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "         APROVISIONAMIENTO LOCAL DE ESCRITORIO REMOTO (RDP)           " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host ""

# * ==============================================================================
# * 2. COMPROBACIÓN DE EDICIÓN DEL SISTEMA OPERATIVO
# * ==============================================================================
try {
    $sku = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).OperatingSystemSKU
    # * SKUs conocidos de Windows Home que no admiten rol de Host RDP
    $homeSkus = @(101, 121, 123, 124, 133, 141)
    if ($homeSkus -contains $sku) {
        Write-Host "[!] ADVERTENCIA: Esta edición de Windows Home no soporta de forma nativa actuar como Host RDP." -ForegroundColor Red
        Write-Host "    Se requiere edición Pro, Enterprise, Education o Windows Server." -ForegroundColor Yellow
        exit 2
    }
} catch {
    Write-Host "[*] No se pudo determinar el SKU del sistema operativo. Continuando..." -ForegroundColor DarkGray
}

# * ==============================================================================
# * 3. CONFIGURACIÓN EN REGISTRO (DIRECTIVAS RDP, NLA Y ASISTENCIA)
# * ==============================================================================
Write-Host "[*] Aplicando directivas de Escritorio Remoto en el Registro..." -ForegroundColor Cyan

$tsPath = 'HKLM:\System\CurrentControlSet\Control\Terminal Server'
$winStationsPath = 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp'
$remoteAssistPath = 'HKLM:\System\CurrentControlSet\Control\Remote Assistance'

try {
    # 1. Habilitar conexiones RDP (fDenyTSConnections = 0)
    if (-not (Test-Path $tsPath)) {
        New-Item -Path $tsPath -Force | Out-Null
    }
    Set-ItemProperty -Path $tsPath -Name 'fDenyTSConnections' -Value 0 -Type DWord -Force
    Write-Host "  [+] Conexiones RDP permitidas (fDenyTSConnections = 0)" -ForegroundColor Green

    # 2. Configuración de NLA (UserAuthentication)
    if (-not (Test-Path $winStationsPath)) {
        New-Item -Path $winStationsPath -Force | Out-Null
    }

    if ($DisableNLA) {
        Set-ItemProperty -Path $winStationsPath -Name 'UserAuthentication' -Value 0 -Type DWord -Force
        Write-Host "  [!] NLA desactivada a solicitud del operador (UserAuthentication = 0)" -ForegroundColor Yellow
    } else {
        Set-ItemProperty -Path $winStationsPath -Name 'UserAuthentication' -Value 1 -Type DWord -Force
        Write-Host "  [+] NLA activada y requerida (UserAuthentication = 1)" -ForegroundColor Green
    }

    # 3. Asistencia Remota (fAllowToGetHelp)
    if (-not (Test-Path $remoteAssistPath)) {
        New-Item -Path $remoteAssistPath -Force | Out-Null
    }
    Set-ItemProperty -Path $remoteAssistPath -Name 'fAllowToGetHelp' -Value 1 -Type DWord -Force
    Write-Host "  [+] Asistencia Remota permitida (fAllowToGetHelp = 1)" -ForegroundColor Green
} catch {
    Write-Host "  [!] Error al configurar directivas en el Registro: $($_.Exception.Message)" -ForegroundColor Red
}

# * ==============================================================================
# * 4. CONFIGURACIÓN DEL FIREWALL DE WINDOWS (MULTI-IDIOMA Y FALLBACK)
# * ==============================================================================
Write-Host "`n[*] Configurando reglas de Firewall para Escritorio Remoto..." -ForegroundColor Cyan

try {
    # * Búsqueda de reglas por grupos estándar tanto en inglés como en español
    $rdpRules = Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object {
        $_.DisplayGroup -in @('Remote Desktop', 'Escritorio remoto') -or
        $_.DisplayName -match 'Remote Desktop|Escritorio remoto'
    }

    if ($rdpRules) {
        $rdpRules | Enable-NetFirewallRule
        Write-Host "  [+] Reglas del grupo de Firewall para Escritorio Remoto habilitadas." -ForegroundColor Green
    } else {
        # * Regla de respaldo directa para puerto TCP 3389 en caso no exista el grupo
        New-NetFirewallRule -DisplayName "Escritorio Remoto - RDP (TCP 3389)" `
            -Direction Inbound -Protocol TCP -LocalPort 3389 `
            -Action Allow -Profile Domain, Private, Public -ErrorAction Stop | Out-Null
        Write-Host "  [+] Regla de Firewall creada para puerto TCP 3389 (Todos los perfiles)." -ForegroundColor Green
    }
} catch {
    Write-Host "  [!] Error al configurar reglas de Firewall: $($_.Exception.Message)" -ForegroundColor Red
}

# * ==============================================================================
# * 5. VALIDACIÓN E INICIO DE SERVICIOS COMPLEMENTARIOS
# * ==============================================================================
Write-Host "`n[*] Configurando e iniciando servicios de soporte y conexión remota..." -ForegroundColor Cyan

$servicios = @(
    @{ Name = "TermService"; Desc = "Servicio de Escritorio Remoto"; Startup = "Automatic" },
    @{ Name = "WinRM"; Desc = "Administración remota de Windows"; Startup = "Automatic" },
    @{ Name = "SessionEnv"; Desc = "Configuración de Escritorio Remoto"; Startup = "Manual" },
    @{ Name = "RasMan"; Desc = "Administrador de conexiones de acceso remoto"; Startup = "Manual" },
    @{ Name = "RemoteRegistry"; Desc = "Registro Remoto"; Startup = "Manual" },
    @{ Name = "LanmanServer"; Desc = "Servidor / Compartición de recursos"; Startup = "Automatic" }
)

foreach ($item in $servicios) {
    try {
        $svc = Get-Service -Name $item.Name -ErrorAction Stop

        # Asegurar tipo de inicio adecuado
        Set-Service -Name $item.Name -StartupType $item.Startup -ErrorAction SilentlyContinue

        # Iniciar si se encuentra detenido
        if ($svc.Status -ne "Running") {
            Start-Service -Name $item.Name -ErrorAction Stop
            Write-Host ("  [+] Servicio {0,-14} ({1}) INICIADO (Inicio: {2})" -f $item.Name, $item.Desc, $item.Startup) -ForegroundColor Green
        } else {
            Write-Host ("  [*] Servicio {0,-14} ({1}) YA EN EJECUCIÓN" -f $item.Name, $item.Desc) -ForegroundColor DarkGray
        }
    } catch {
        Write-Host ("  [!] Error con servicio {0}: {1}" -f $item.Name, $_.Exception.Message) -ForegroundColor Yellow
    }
}

# * ==============================================================================
# * 6. ASIGNACIÓN OPCIONAL DE USUARIOS AL GRUPO DE RDP
# * ==============================================================================
if ($Users -and $Users.Count -gt 0) {
    Write-Host "`n[*] Agregando usuarios al grupo local 'Remote Desktop Users'..." -ForegroundColor Cyan

    # * Detectar nombre del grupo local en español o inglés
    $rdpGroup = "Usuarios de escritorio remoto"
    try {
        Get-LocalGroup -Name $rdpGroup -ErrorAction Stop | Out-Null
    } catch {
        $rdpGroup = "Remote Desktop Users"
    }

    foreach ($u in $Users) {
        try {
            Add-LocalGroupMember -Group $rdpGroup -Member $u -ErrorAction Stop
            Write-Host "  [+] Miembro agregado: $u -> $rdpGroup" -ForegroundColor Green
        } catch {
            Write-Host "  [!] No se pudo agregar '$u': $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
}

# * ==============================================================================
# * 7. RESUMEN FINAL Y DATOS DE CONEXIÓN
# * ==============================================================================
Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "              RESUMEN DE CONECTIVIDAD LOCAL RDP                       " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host ("  Equipo / Hostname   : {0}" -f $env:COMPUTERNAME) -ForegroundColor White

try {
    $ips = Get-NetIPAddress -AddressFamily IPv4 -InterfaceAlias '*Ethernet*', '*Wi-Fi*' -ErrorAction SilentlyContinue |
    Where-Object { $_.IPAddress -notmatch '^(169\.254|127\.)' } |
    Select-Object -ExpandProperty IPAddress

    if ($ips) {
        Write-Host "  Dirección(es) IPv4  : $($ips -join ', ')" -ForegroundColor Cyan
    } else {
        Write-Host "  Dirección(es) IPv4  : No se detectó interfaz activa con IPv4" -ForegroundColor Yellow
    }
} catch {
    Write-Host "  Dirección(es) IPv4  : Error al obtener interfaces de red" -ForegroundColor Yellow
}

Write-Host "  Puerto de escucha   : 3389 (TCP)" -ForegroundColor Green
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "[OK] Proceso de aprovisionamiento completado con éxito.`n" -ForegroundColor Green