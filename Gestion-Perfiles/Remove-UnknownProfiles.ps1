# ==============================================================================
# DEPURACIÓN DE PERFILES DE RED INEXISTENTES / CUENTAS DESCONOCIDAS EN DOMINIO
# ==============================================================================

Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "     DEPURACIÓN DE PERFILES DE USUARIO INEXISTENTES EN DOMINIO       " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host ""

$sw = [System.Diagnostics.Stopwatch]::StartNew()

# * ==============================================================================
# * 1. VALIDACIÓN PREVIA DE PERTENENCIA A DOMINIO (FAIL-FAST)
# * ==============================================================================
Write-Host "[*] Comprobando pertenencia a dominio del equipo..." -ForegroundColor Gray
$compSys = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue

if (-not $compSys -or -not $compSys.PartOfDomain) {
    $grupoOdominio = if ($compSys.Domain) { $compSys.Domain } else { "Grupo de Trabajo" }
    Write-Host "`n[ERROR FATAL] Operación cancelada por seguridad." -ForegroundColor Red
    Write-Host "              El equipo NO pertenece a un dominio de red activo (Detectado: $grupoOdominio)." -ForegroundColor Yellow
    Write-Host "              Se requiere comunicación con el Dominio para no catalogar erróneamente cuentas válidas como desconocidas.`n" -ForegroundColor DarkGray
    exit 1
}

Write-Host "  [+] Equipo unido a dominio correctamente:" -ForegroundColor Green
Write-Host "      Equipo  : $($compSys.Name)" -ForegroundColor DarkGray
Write-Host "      Dominio : $($compSys.Domain)" -ForegroundColor DarkGray

# * ==============================================================================
# * 2. CONTEO INICIAL DE PERFILES REGISTRADOS
# * ==============================================================================
Write-Host "`n[*] Consultando perfiles registrados en el sistema (Win32_UserProfile)..." -ForegroundColor Cyan
$perfiles = Get-CimInstance -ClassName Win32_UserProfile -ErrorAction SilentlyContinue

if (-not $perfiles -or $perfiles.Count -eq 0) {
    Write-Host "  [!] No se encontraron perfiles registrados en el equipo." -ForegroundColor Yellow
    Write-Host "`n======================================================================`n" -ForegroundColor Cyan
    exit 0
}

$totalInicial = $perfiles.Count
Write-Host "  [+] Total de perfiles registrados al inicio: $totalInicial`n" -ForegroundColor Yellow

$totalConservados = 0
$totalEliminados = 0
$totalFallos = 0
$contador = 0

# * ==============================================================================
# * 3. ANÁLISIS Y DEPURACIÓN DE PERFILES (LÓGICA NATIVA PRESERVADA)
# * ==============================================================================
Write-Host "----------------------------------------------------------------------" -ForegroundColor DarkGray
Write-Host " INICIANDO EVALUACIÓN DE IDENTIDAD POR CADA PERFIL" -ForegroundColor Cyan
Write-Host "----------------------------------------------------------------------" -ForegroundColor DarkGray

foreach ($u in $perfiles) {
    $contador++
    Write-Host ""
    Write-Host "[$contador/$totalInicial] Evaluando SID: $($u.SID)" -ForegroundColor DarkCyan

    try {
        # * Intento de resolución del SID en Active Directory / Autoridad Local
        $objSID = New-Object System.Security.Principal.SecurityIdentifier($u.SID) -ErrorAction Stop
        $objUser = $objSID.Translate([System.Security.Principal.NTAccount])

        # Cuenta válida y existente en el dominio/sistema
        Write-Host "  [+] ESTADO : CONSERVADO (Cuenta activa)" -ForegroundColor Green
        Write-Host "      Usuario: $($objUser.Value)" -ForegroundColor Gray
        Write-Host "      Ruta   : $($u.LocalPath)" -ForegroundColor DarkGray
        Write-Host "      SID    : $($u.SID)" -ForegroundColor DarkGray
        $totalConservados++
    }
    catch {
        # ! Fallo de traducción: El SID no existe en el controlador de dominio (Cuenta dada de baja o eliminada)
        Write-Host "  [!] ESTADO : CUENTA DESCONOCIDA / INEXISTENTE EN LA RED" -ForegroundColor Yellow
        Write-Host "      Ruta   : $($u.LocalPath)" -ForegroundColor DarkGray
        Write-Host "      SID    : $($u.SID)" -ForegroundColor DarkGray
        Write-Host "      --> Procediendo con eliminación limpia oficial (Remove-CimInstance)..." -ForegroundColor Yellow

        try {
            # Eliminación formal del perfil a nivel sistema de archivos y registro
            Remove-CimInstance -InputObject $u -ErrorAction Stop
            Write-Host "      [+] PERFIL ELIMINADO EXITOSAMENTE." -ForegroundColor Green
            $totalEliminados++
        }
        catch {
            Write-Host "      [ERROR] No se pudo eliminar el perfil: $($_.Exception.Message)" -ForegroundColor Red
            $totalFallos++
        }
    }
}

$sw.Stop()

# * ==============================================================================
# * 4. REPORTE RESUMEN FINAL DE LO EJECUTADO
# * ==============================================================================
Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "                        RESUMEN DE OPERACIÓN                          " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host ("Equipo evaluado                              : {0}" -f $compSys.Name) -ForegroundColor Gray
Write-Host ("Dominio corporativo                          : {0}" -f $compSys.Domain) -ForegroundColor Gray
Write-Host ("Total de perfiles registrados al inicio      : {0}" -f $totalInicial) -ForegroundColor Yellow
Write-Host ("Perfiles válidos conservados en el sistema   : {0}" -f $totalConservados) -ForegroundColor Green
Write-Host ("Perfiles inexistentes eliminados con éxito   : {0}" -f $totalEliminados) -ForegroundColor $(if ($totalEliminados -gt 0) { 'Green' } else { 'Gray' })
Write-Host ("Fallos al intentar eliminar perfiles         : {0}" -f $totalFallos) -ForegroundColor $(if ($totalFallos -gt 0) { 'Red' } else { 'Gray' })
Write-Host ("Tiempo total de ejecución                    : {0}" -f $sw.Elapsed.ToString('mm\:ss')) -ForegroundColor Cyan
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "Proceso de depuración finalizado.`n" -ForegroundColor Green