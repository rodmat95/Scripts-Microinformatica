<#
    Start-RDPServices.ps1
    Version: 2.0
    Activación, habilitación y diagnóstico de Escritorio Remoto (RDP)
    Ámbito: Remoto (Ejecución sobre equipos remotos mediante WinRM)

    Requisitos:
    - WinRM habilitado y accesible en el equipo destino
    - Privilegios administrativos sobre la máquina remota
#>

[CmdletBinding()]
param(
    # * Hostname o dirección IP del equipo remoto
    [Parameter(Position = 0)]
    [string]$Hostname,

    # * Conmutador para desactivar NLA en el equipo remoto si se requiere
    [Parameter()]
    [switch]$DisableNLA
)

# * ==============================================================================
# * 1. SOLICITUD INTERACTIVA DE HOSTNAME SI NO SE ESPECIFICA
# * ==============================================================================
if ([string]::IsNullOrWhiteSpace($Hostname)) {
    $Hostname = Read-Host "Ingresa el nombre o IP del equipo remoto"
}

$remote = $Hostname.Trim()
if ([string]::IsNullOrWhiteSpace($remote)) {
    Write-Host "[ERROR] Debes proporcionar un nombre o IP válido." -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "            ACTIVACIÓN Y DIAGNÓSTICO REMOTO DE RDP                    " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "[*] Equipo destino : $remote" -ForegroundColor White
Write-Host ""

# * ==============================================================================
# * 2. EJECUCIÓN DEL BLOQUE DE REPARACIÓN Y HABILITACIÓN EN EL HOST REMOTO
# * ==============================================================================
Write-Host "[*] Conectando mediante WinRM a '$remote'..." -ForegroundColor Gray

try {
    Invoke-Command -ComputerName $remote -ErrorAction Stop -ArgumentList $DisableNLA -ScriptBlock {
        param($NlaDisabled)

        Write-Host "============================================================" -ForegroundColor DarkGray
        Write-Host "  REPARACIÓN Y HABILITACIÓN EN: $env:COMPUTERNAME           " -ForegroundColor Yellow
        Write-Host "============================================================" -ForegroundColor DarkGray

        # ------------------------------------------------------------------
        # 1. Configuración de Registro RDP, NLA y Asistencia en el remoto
        # ------------------------------------------------------------------
        $tsPath = 'HKLM:\System\CurrentControlSet\Control\Terminal Server'
        $winStationsPath = 'HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp'
        $remoteAssistPath = 'HKLM:\System\CurrentControlSet\Control\Remote Assistance'

        try {
            if (-not (Test-Path $tsPath)) {
                New-Item -Path $tsPath -Force | Out-Null
            }
            Set-ItemProperty -Path $tsPath -Name 'fDenyTSConnections' -Value 0 -Type DWord -Force
            Write-Host "  [+] Directiva de Registro: RDP Habilitado (fDenyTSConnections = 0)" -ForegroundColor Green

            if (-not (Test-Path $winStationsPath)) {
                New-Item -Path $winStationsPath -Force | Out-Null
            }

            if ($NlaDisabled) {
                Set-ItemProperty -Path $winStationsPath -Name 'UserAuthentication' -Value 0 -Type DWord -Force
                Write-Host "  [!] Directiva NLA: Desactivada a solicitud (UserAuthentication = 0)" -ForegroundColor Yellow
            } else {
                Set-ItemProperty -Path $winStationsPath -Name 'UserAuthentication' -Value 1 -Type DWord -Force
                Write-Host "  [+] Directiva NLA: Activada y requerida (UserAuthentication = 1)" -ForegroundColor Green
            }

            if (-not (Test-Path $remoteAssistPath)) {
                New-Item -Path $remoteAssistPath -Force | Out-Null
            }
            Set-ItemProperty -Path $remoteAssistPath -Name 'fAllowToGetHelp' -Value 1 -Type DWord -Force
            Write-Host "  [+] Asistencia Remota: Habilitada (fAllowToGetHelp = 1)" -ForegroundColor Green
        } catch {
            Write-Host "  [!] Error al configurar el Registro remoto: $($_.Exception.Message)" -ForegroundColor Red
        }

        # ------------------------------------------------------------------
        # 2. Configuración de Reglas de Firewall en el remoto
        # ------------------------------------------------------------------
        try {
            $rdpRules = Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object {
                $_.DisplayGroup -in @('Remote Desktop', 'Escritorio remoto') -or
                $_.DisplayName -match 'Remote Desktop|Escritorio remoto'
            }

            if ($rdpRules) {
                $rdpRules | Enable-NetFirewallRule
                Write-Host "  [+] Reglas de Firewall para Escritorio Remoto habilitadas." -ForegroundColor Green
            } else {
                New-NetFirewallRule -DisplayName "Escritorio Remoto - RDP (TCP 3389)" `
                    -Direction Inbound -Protocol TCP -LocalPort 3389 `
                    -Action Allow -Profile Domain, Private, Public -ErrorAction Stop | Out-Null
                Write-Host "  [+] Regla de Firewall creada para puerto TCP 3389 (Todos los perfiles)." -ForegroundColor Green
            }
        } catch {
            Write-Host "  [!] Error al configurar Firewall remoto: $($_.Exception.Message)" -ForegroundColor Red
        }

        # ------------------------------------------------------------------
        # 3. Servicios de conectividad y remoteo
        # ------------------------------------------------------------------
        $servicios = @(
            @{ Name = "TermService"; Desc = "Escritorio Remoto"; Startup = "Automatic" },
            @{ Name = "WinRM"; Desc = "Administración remota"; Startup = "Automatic" },
            @{ Name = "SessionEnv"; Desc = "Configuración RDP"; Startup = "Manual" },
            @{ Name = "RasMan"; Desc = "Acceso remoto"; Startup = "Manual" },
            @{ Name = "RemoteRegistry"; Desc = "Registro Remoto"; Startup = "Manual" },
            @{ Name = "LanmanServer"; Desc = "Servidor / Recursos compartidos"; Startup = "Automatic" }
        )

        Write-Host "`n  [*] Verificando e iniciando servicios de conexión:" -ForegroundColor Cyan

        foreach ($s in $servicios) {
            try {
                $svc = Get-Service -Name $s.Name -ErrorAction Stop

                # Ajustar inicio
                Set-Service -Name $s.Name -StartupType $s.Startup -ErrorAction SilentlyContinue

                if ($svc.Status -ne "Running") {
                    Start-Service -Name $s.Name -ErrorAction Stop
                    Write-Host ("    [+] {0,-14} : INICIADO (Inicio: {1})" -f $s.Name, $s.Startup) -ForegroundColor Green
                } else {
                    Write-Host ("    [*] {0,-14} : YA EN EJECUCIÓN" -f $s.Name) -ForegroundColor DarkGray
                }
            } catch {
                Write-Host ("    [!] {0,-14} : Error - {1}" -f $s.Name, $_.Exception.Message) -ForegroundColor Yellow
            }
        }
    }
} catch {
    Write-Host "`n[ERROR FATAL] No se pudo establecer conexión remota mediante WinRM con '$remote'." -ForegroundColor Red
    Write-Host "Detalle: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

# * ==============================================================================
# * 3. PRUEBA DE CONECTIVIDAD FINAL AL PUERTO 3389 (TCP)
# * ==============================================================================
Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "            VERIFICACIÓN DE CONECTIVIDAD DE RED                       " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "[*] Comprobando disponibilidad del puerto 3389 en '$remote'..." -ForegroundColor Gray

try {
    $test = Test-NetConnection -ComputerName $remote -Port 3389 -WarningAction SilentlyContinue
    if ($test.TcpTestSucceeded) {
        Write-Host "  [OK] Conexión RDP exitosa: El puerto 3389 responde en '$remote'." -ForegroundColor Green
        Write-Host "  [+] Ya puedes conectarte usando 'Join-RDP.ps1' o 'mstsc /v:$remote'." -ForegroundColor Cyan
    } else {
        Write-Host "  [!] El puerto 3389 no respondió en '$remote'." -ForegroundColor Yellow
        Write-Host "      Es posible que un firewall intermedio o antivirus de endpoint esté filtrando el tráfico." -ForegroundColor DarkGray
    }
} catch {
    Write-Host "  [!] No se pudo completar la prueba de socket TCP: $($_.Exception.Message)" -ForegroundColor Yellow
}

Write-Host "======================================================================`n" -ForegroundColor Cyan