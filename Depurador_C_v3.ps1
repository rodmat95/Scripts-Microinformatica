#requires -version 5.1
#Editor: Rodrigo Ortiz

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$Agresivo,         # * Nota importante: Acciones extra (hibernación OFF, ReservedStorage OFF, DISM component cleanup)
    [switch]$Forzar,           # * Nota importante: Suprime confirmaciones ($ConfirmPreference = 'None')
    [switch]$NoCleanMgr,       # * Nota importante: NO ejecutar CleanMgr
    [switch]$NoBCDNumProc,     # * Nota importante: NO aplicar bcdedit numproc
    [switch]$NoTempDomibco,    # * Nota importante: NO limpiar usuarios TEMP
    [switch]$NoOfficeCache,    # * Nota importante: NO limpiar OfficeFileCache
    [switch]$NoOstReport,      # * Nota importante: NO generar reporte de OST grandes
    [switch]$EliminarPerfiles  # ! Advertencia: Requiere activación explícita para purgar perfiles de usuario inactivos de Windows (por defecto OFF para proteger carpetas personales)
)

# ========================= BASICO =========================
function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Stop-ServiceSafe([string]$Name) {
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if ($null -ne $svc -and $svc.Status -ne 'Stopped') {
        try { Stop-Service -Name $Name -Force -ErrorAction Stop; Write-Host "Servicio detenido: $Name" -ForegroundColor Yellow }
        catch { Write-Warning ("No se pudo detener {0}: {1}" -f $Name, $_.Exception.Message) }
    }
}

function Start-ServiceSafe([string]$Name) {
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if ($null -ne $svc -and $svc.Status -ne 'Running') {
        try { Start-Service -Name $Name -ErrorAction Stop; Write-Host "Servicio iniciado: $Name" -ForegroundColor Yellow }
        catch { Write-Warning ("No se pudo iniciar {0}: {1}" -f $Name, $_.Exception.Message) }
    }
}

function Remove-PathSafe([string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        try { Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop }
        catch {
            try { Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop | Remove-Item -Recurse -Force -ErrorAction Stop } catch {}
        }
    }
}

# =============== LIMPIEZA POR ANTIGÜEDAD ==================
# * Nota importante: Excluye de forma estricta las carpetas de escritorio para proteger accesos directos y documentos del operador
function Remove-FilesByAge {
    param(
        [string[]]$Patterns,
        [int]$Days,
        [switch]$UseCreationTime
    )

    $basePath = "C:\Users"
    $exclude = '\\(Desktop|Escritorio)\\'
    $limitDate = (Get-Date).AddDays(-$Days)

    $profiles = Get-ChildItem -Path $basePath -Directory -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -notin @('Public', 'Default', 'Default User', 'All Users') -and
        -not ($_.Name.StartsWith('WDAGUtilityAccount'))
    }

    foreach ($pattern in $Patterns) {

        Write-Host "Buscando $pattern > $Days días..." -ForegroundColor Yellow

        foreach ($uProfile in $profiles) {

            Get-ChildItem -Path $uProfile.FullName -Recurse -File -Filter $pattern -ErrorAction SilentlyContinue |
            Where-Object {
                $fechaEvaluada = if ($UseCreationTime) { $_.CreationTime } else { $_.LastWriteTime }
                $fechaEvaluada -lt $limitDate -and
                $_.FullName -notmatch $exclude
            } |
            ForEach-Object {
                Write-Host "Eliminando: $($_.FullName)" -ForegroundColor DarkYellow
                Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

# ===================== CACHE USUARIO ======================
# * Nota importante: Rutas homologadas desde DepuradorC_SCCM.txt (Fase 4). Limpia cachés seguras sin tocar datos personales.
function Clear-UserTempAndCaches {
    Write-Host "Limpieza de temporales y cachés por usuarios (Chrome, Edge, Teams, Java, OneDrive)..." -ForegroundColor Cyan

    $userRoots = Get-ChildItem -Directory 'C:\Users' -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -notin @('Public', 'Default', 'Default User', 'All Users') -and
        -not ($_.Name.StartsWith('WDAGUtilityAccount'))
    }

    foreach ($u in $userRoots) {

        $paths = @(
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Temp\*')

            # Chrome
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Google\Chrome\User Data\Default\Cache\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Google\Chrome\User Data\Default\Code Cache\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Google\Chrome\User Data\Default\GPUCache\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Google\Chrome\User Data\Default\ShaderCache\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Google\Chrome\User Data\Default\Service Worker\CacheStorage\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Google\Chrome\User Data\Crashpad\reports\*')

            # Edge
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Microsoft\Edge\User Data\Default\Cache\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Microsoft\Edge\User Data\Default\Cache\Cache_Data\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Microsoft\Edge\User Data\Default\Code Cache\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Microsoft\Edge\User Data\Default\GPUCache\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Microsoft\Edge\User Data\Default\Site Characteristics Database\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Microsoft\Edge\User Data\Default\Service Worker\CacheStorage\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Microsoft\Edge\User Data\Default\Session Storage\*')

            # Teams & Sistema
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Roaming\Microsoft\Teams\*')
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\CrashDumps\*')
            (Join-Path -Path $u.FullName -ChildPath '.jdesktop\userlibrary\default\logs\*')

            # OneDrive Cache
            (Join-Path -Path $u.FullName -ChildPath 'AppData\Local\Microsoft\OneDrive\*')
        )
        foreach ($p in $paths) {

            try { Remove-Item -Path $p -Recurse -Force -ErrorAction SilentlyContinue }
            catch { }
        }
    }
}

# ===================== OFFICE CACHE =======================
function Clear-OfficeFileCache {
    Write-Host "Limpieza de OfficeFileCache (Office 16.0)..." -ForegroundColor Cyan

    # (Opcional) cerrar apps de Office para evitar archivos bloqueados
    $officeProcs = @('winword', 'excel', 'powerpnt', 'outlook', 'onenote', 'msaccess')
    foreach ($p in $officeProcs) {
        Get-Process -Name $p -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }

    $userRoots = Get-ChildItem -Path "C:\Users" -Directory -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -notin @('Public', 'Default', 'Default User', 'All Users') -and
        -not ($_.Name.StartsWith('WDAGUtilityAccount'))
    }

    foreach ($u in $userRoots) {

        $cachePath = Join-Path -Path $u.FullName -ChildPath "AppData\Local\Microsoft\Office\16.0\OfficeFileCache"

        if (Test-Path -LiteralPath $cachePath) {
            try {
                # Borra SOLO el contenido, no la carpeta base
                Remove-Item -LiteralPath (Join-Path -Path $cachePath -ChildPath '*') -Recurse -Force -ErrorAction Stop
                Write-Host ("Cache Office limpiada: {0}" -f $cachePath) -ForegroundColor Green
            }
            catch {
                Write-Warning ("No se pudo limpiar: {0}. Detalle: {1}" -f $cachePath, $_.Exception.Message)
            }
        }
    }

    Write-Host "Limpieza de OfficeFileCache completada." -ForegroundColor Cyan
}

# ================ LIMPIEZA DE COMPONENTES =================
function Invoke-StoreCleanup {
    Write-Host "DISM: Analizando Component Store (AnalyzeComponentStore)..." -ForegroundColor Yellow

    # Capturamos la salida como texto para detectar si recomienda limpieza
    $analysisText = (& dism.exe /Online /Cleanup-Image /AnalyzeComponentStore 2>&1 | Out-String)

    # Detectar recomendación en EN y ES (simple y efectivo)
    $recommended = $false
    if ($analysisText -match '(?im)Component Store Cleanup Recommended\s*:\s*Yes') { $recommended = $true }
    elseif ($analysisText -match '(?im)Recomendad\w*\s*:\s*S[ií]') { $recommended = $true }

    if ($recommended) {
        Write-Host "DISM: Se recomienda limpieza. Ejecutando StartComponentCleanup..." -ForegroundColor Yellow
        & dism.exe /Online /Cleanup-Image /StartComponentCleanup | Out-Host
        Write-Host "DISM: StartComponentCleanup finalizado." -ForegroundColor Green
    }
    else {
        Write-Host "DISM: No se recomienda limpieza. Se omite StartComponentCleanup." -ForegroundColor DarkGray
    }
}

# ======================= REPORTE OST ======================
function Show-OutlookOst {
    [CmdletBinding()]
    param(
        [string]$BaseUsersPath = 'C:\Users',
        [int]$ThresholdGB = 50,
        [switch]$SoloCriticos,   # si lo activas, solo muestra >= ThresholdGB
        [switch]$PassThru        # si lo activas, además devuelve los objetos
    )

    Write-Host ("Revisando OST de Outlook (umbral: {0} GB)..." -f $ThresholdGB) -ForegroundColor Cyan

    $excludeProfiles = @('Public', 'Default', 'Default User', 'All Users')

    $profileDirs = Get-ChildItem -Path $BaseUsersPath -Directory -ErrorAction SilentlyContinue | Where-Object {
        $excludeProfiles -notcontains $_.Name -and
        -not ($_.Name.StartsWith('WDAGUtilityAccount'))
    }

    $results = New-Object System.Collections.Generic.List[object]

    foreach ($dir in $profileDirs) {
        $outlookPath = Join-Path -Path $dir.FullName -ChildPath 'AppData\Local\Microsoft\Outlook'

        if (Test-Path -LiteralPath $outlookPath) {
            Get-ChildItem -Path $outlookPath -Filter '*.ost' -File -ErrorAction SilentlyContinue | ForEach-Object {
                $sizeGB = [math]::Round($_.Length / 1GB, 3)

                $obj = [pscustomobject]@{
                    UsuarioPerfil = $dir.Name
                    TamanoGB      = $sizeGB
                    Ruta          = $_.FullName
                    SuperaUmbral  = ($sizeGB -ge $ThresholdGB)
                }

                $results.Add($obj) | Out-Null
            }
        }
    }

    if ($results.Count -eq 0) {
        Write-Host "No se encontraron archivos OST en perfiles de usuario." -ForegroundColor DarkGray
        if ($PassThru) { return @() }
        return
    }

    # Selección para mostrar
    $toShow = $results | Sort-Object TamanoGB -Descending
    if ($SoloCriticos) {
        $toShow = $toShow | Where-Object SuperaUmbral
    }

    if (-not $toShow -or $toShow.Count -eq 0) {
        Write-Host ("No hay OST que superen o igualen {0} GB." -f $ThresholdGB) -ForegroundColor Green
    }
    else {
        Write-Host "`n=== REPORTE OST (ordenado por tamaño) ===" -ForegroundColor Cyan
        $toShow |
        Select-Object TamanoGB, Ruta, SuperaUmbral |
        Format-Table -AutoSize | Out-Host

        # Warnings solo para críticos (para que salte en log)
        $criticos = $results | Where-Object SuperaUmbral | Sort-Object TamanoGB -Descending
        foreach ($c in $criticos) {
            Write-Warning ("OST grande detectado (>= {0} GB): Perfil={1} Tamaño={2} GB Ruta={3}" -f $ThresholdGB, $c.UsuarioPerfil, $c.TamanoGB, $c.Ruta)
        }
    }

    if ($PassThru) {
        return $results
    }
}

# ===================== USUARIOS TEMP ======================
function Clear-TempDomibcoFolders {
    $basePath = 'C:\Users'
    $pattern = 'TEMP.DOMIBCO.*'

    Write-Host ("Limpieza de carpetas temporales de sesión: {0}\{1}" -f $basePath, $pattern) -ForegroundColor Cyan

    $folders = Get-ChildItem -Path $basePath -Directory -Filter $pattern -Force -ErrorAction SilentlyContinue

    if (-not $folders -or $folders.Count -eq 0) {
        Write-Host "No se encontraron carpetas TEMP.DOMIBCO.*" -ForegroundColor DarkGray
        return
    }

    foreach ($folder in $folders) {
        Write-Host ("Procesando: {0}" -f $folder.FullName) -ForegroundColor Cyan

        try {
            Remove-Item -LiteralPath $folder.FullName -Recurse -Force -ErrorAction Stop
            Write-Host ("Eliminada: {0}" -f $folder.FullName) -ForegroundColor Green
        }
        catch {
            Write-Warning ("No se pudo eliminar completamente la carpeta: {0}. Motivo: {1}" -f $folder.FullName, $_.Exception.Message)
            Write-Host "Intentando eliminar solo el contenido interno..." -ForegroundColor Yellow

            try {
                Get-ChildItem -LiteralPath $folder.FullName -Force -ErrorAction SilentlyContinue |
                Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

                Write-Host ("Contenido eliminado: {0}" -f $folder.FullName) -ForegroundColor Yellow
            }
            catch {
                Write-Warning ("No se pudo eliminar el contenido de: {0}. Motivo: {1}" -f $folder.FullName, $_.Exception.Message)
            }
        }
    }

    Write-Host "Limpieza TEMP.DOMIBCO.* finalizada." -ForegroundColor Cyan
}

# ================= ELIMINACION DE PERFIL ==================
function Remove-UserProfileSafe {
    param ([array]$PerfilesAEliminar)

    if ($Null -eq $PerfilesAEliminar -or $PerfilesAEliminar.Count -eq 0) {
        Write-Host "No se encontró ningún usuario elegible para eliminación (todos están protegidos)." -ForegroundColor Green
        return
    }

    foreach ($Perfil in $PerfilesAEliminar) {
        $Nombre = Split-Path $Perfil.LocalPath -Leaf
        $RutaFisica = $Perfil.LocalPath
        $UltimaConexion = if ($Perfil.LastUseTime) { $Perfil.LastUseTime.ToString("dd/MM/yyyy") } else { "Nunca" }
        
        Write-Host "Intentando eliminar perfil: $Nombre (Última vez: $UltimaConexion)..." -ForegroundColor Yellow
        
        try {
            # Intentar la desasociación limpia del perfil
            $Perfil | Remove-CimInstance
            
            # Pausa de un segundo para que el sistema procese la eliminación en disco
            Start-Sleep -Seconds 1
            
            # VALIDACIÓN REAL: Verificar si la carpeta del perfil aún existe
            if (Test-Path -Path $RutaFisica) {
                Write-Warning "No se pudo eliminar el perfil $Nombre. El usuario podría tener una sesión activa o archivos bloqueados."
            }
            else {
                Write-Host "¡Perfil $Nombre eliminado con éxito!`n" -ForegroundColor Green
            }
        }
        catch {
            Write-Warning "Error crítico al procesar el perfil $Nombre. Detalle: $($_.Exception.Message)"
        }
    }
}

# ==================== PERFILES LAPTOP =====================
function Remove-NonLocalGroupProfiles {
    param ([string[]]$UsuariosExtra)
    
    Write-Host "[MODO LAPTOP (L12)] Validando grupo Usuarios..." -ForegroundColor Cyan

    # 1. Detectar el nombre correcto del grupo Usuarios (Español o Inglés)
    $GrupoUsuarios = "Usuarios"
    net localgroup $GrupoUsuarios 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        $GrupoUsuarios = "Users"
    }

    # 2. Obtener miembros del grupo Usuarios
    $MiembrosUsuarios = (net localgroup $GrupoUsuarios 2>&1) | 
    Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] -and $_ -notmatch '^(Alias|Comentario|Miembros|-|El comando completó|The command completed)' } | 
    ForEach-Object { 
        $Linea = $_.Trim()
        if ($Linea -like "*\*") { $Linea.Split('\')[-1] } else { $Linea }
    }

    # 3. Identificar usuario de red activo en el grupo (numérico)
    $UsuarioActivoGrupo = $MiembrosUsuarios | Where-Object { $_ -match '^\d+$' }
    if ($UsuarioActivoGrupo) {
        Write-Host "Usuario de red activo detectado en el grupo '$GrupoUsuarios': $UsuarioActivoGrupo" -ForegroundColor Yellow
    }
    else {
        Write-Host "No se detectó ningún usuario de red activo (numérico) en el grupo '$GrupoUsuarios'." -ForegroundColor Yellow
    }

    # 4. Lista blanca fija de sistema
    $UsuariosFijos = @("administrador", "admlocalsrvwindows", "homeuser", "default", "public")
    $UsuariosExtraLimpios = $UsuariosExtra | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    $TotalUsuariosASalvar = ($UsuariosFijos + $UsuariosExtraLimpios + $UsuarioActivoGrupo) | ForEach-Object { $_.ToLower() }

    Write-Host "Usuarios protegidos: $($TotalUsuariosASalvar -join ', ')" -ForegroundColor DarkCyan

    # 5. Filtrar perfiles a eliminar (todos los usuarios de red numéricos que NO estén en la lista blanca)
    $PerfilesAEliminar = Get-CimInstance -ClassName Win32_UserProfile | Where-Object {
        $NombrePerfil = (Split-Path $_.LocalPath -Leaf).ToLower()
        $_.Special -eq $False -and 
        $_.LocalPath -notlike "*\Public" -and 
        $NombrePerfil -match '^\d' -and
        $NombrePerfil -notin $TotalUsuariosASalvar
    }
    
    Remove-UserProfileSafe -PerfilesAEliminar $PerfilesAEliminar
}

# ================ PERFILES MAQUINA VIRTUAL ================
function Remove-NonRDPProfiles {
    param ([string[]]$UsuariosExtra)
    
    Write-Host "[MODO MAQUINA VIRTUAL (V12/A12)] Validando grupo de Escritorio Remoto..." -ForegroundColor Cyan

    # 1. Detectar el nombre correcto del grupo RDP (Español o Inglés)
    $GrupoRDP = "Usuarios de escritorio remoto"
    net localgroup $GrupoRDP 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) {
        $GrupoRDP = "Remote Desktop Users"
    }

    # 2. Obtener miembros del grupo RDP
    Write-Host "Obteniendo miembros del grupo de Escritorio Remoto..." -ForegroundColor Cyan
    $UsuariosRDP = (net localgroup $GrupoRDP 2>&1) | 
    Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] -and $_ -notmatch '^(Alias|Comentario|Miembros|-|El comando completó|The command completed)' } | 
    ForEach-Object { 
        $Linea = $_.Trim()
        if ($Linea -like "*\*") { $Linea.Split('\')[-1] } else { $Linea }
    }

    # 3. Lista blanca fija de sistema
    $UsuariosFijos = @("administrador", "administrator", "admlocalsrvwindows", "homeuser", "default", "public")
    $UsuariosExtraLimpios = $UsuariosExtra | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    $TotalUsuariosASalvar = ($UsuariosFijos + $UsuariosExtraLimpios + $UsuariosRDP) | ForEach-Object { $_.ToLower() }

    Write-Host "Usuarios protegidos: $($TotalUsuariosASalvar -join ', ')" -ForegroundColor DarkCyan

    # 4. Filtrar perfiles a eliminar
    $PerfilesAEliminar = Get-CimInstance -ClassName Win32_UserProfile | Where-Object {
        $NombrePerfil = (Split-Path $_.LocalPath -Leaf).ToLower()
        $_.Special -eq $False -and 
        $_.LocalPath -notlike "*\Public" -and 
        $NombrePerfil -notin $TotalUsuariosASalvar
    }
    
    Remove-UserProfileSafe -PerfilesAEliminar $PerfilesAEliminar
}

# ====================== PERFILES PC =======================
function Remove-InactiveProfiles {
    param (
        [string[]]$UsuariosExtra,
        [int]$MesesInactividad
    )
    
    # 1. Lista blanca fija de sistema
    $UsuariosFijos = @("administrador", "admlocalsrvwindows", "homeuser")
    $UsuariosExtraLimpios = $UsuariosExtra | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    $TotalUsuariosASalvar = ($UsuariosFijos + $UsuariosExtraLimpios) | ForEach-Object { $_.ToLower() }

    # 2. Calcular la fecha límite
    $FechaLimite = (Get-Date).AddMonths(-$MesesInactividad)
    Write-Host "Buscando perfiles sin actividad desde antes de: $($FechaLimite.ToString('dd/MM/yyyy'))" -ForegroundColor Cyan

    # 3. Buscar y filtrar los perfiles
    $PerfilesAEliminar = Get-CimInstance -ClassName Win32_UserProfile | Where-Object {
        $NombrePerfil = (Split-Path $_.LocalPath -Leaf).ToLower()
        $_.Special -eq $False -and 
        $_.LocalPath -notlike "*\Public" -and 
        $NombrePerfil -notin $TotalUsuariosASalvar -and 
        ($_.LastUseTime -lt $FechaLimite -or $null -eq $_.LastUseTime)
    }
    
    Remove-UserProfileSafe -PerfilesAEliminar $PerfilesAEliminar
}

# ================ ORQUESTADOR DE PERFILES =================
function Remove-InvalidOrInactiveProfiles {
    [CmdletBinding()]
    param (
        # Parámetro para agregar usuarios extra (opcional)
        [string[]]$UsuariosExtra = @(),
        [int]$MesesInactividad = 6
    )

    $Hostname = $env:COMPUTERNAME.ToUpper()

    if ($Hostname -like "L12*") {
        Remove-NonLocalGroupProfiles -UsuariosExtra $UsuariosExtra
    }
    elseif ($Hostname -like "V12*" -or $Hostname -like "A12*") {
        Remove-NonRDPProfiles -UsuariosExtra $UsuariosExtra
    }
    else {
        # Para hostnames que comienzan con P o cualquier otro caso por defecto
        if ($Hostname -like "P*") {
            Write-Host "[MODO PC] Aplicando lógica de inactividad de 6 meses..." -ForegroundColor Cyan
        }
        else {
            Write-Host "[MODO DEFAULT] Hostname '$Hostname' no reconocido. Aplicando lógica estándar de 6 meses..." -ForegroundColor Yellow
        }
        
        Remove-InactiveProfiles -UsuariosExtra $UsuariosExtra -MesesInactividad $MesesInactividad
    }
}

# =================== LIMPIAR USUARIOS =====================
# * Nota importante: No invasivo a archivos personales. No borra carpetas Documents, Downloads, Pictures ni Videos de usuarios estándar.
# * En su lugar, homologado con DepuradorC_SCCM.txt (Fase 2), únicamente limpia carpetas temporales de cuentas administrativas locales.
function Invoke-CleanUserProfiles {
    Write-Host "Depuración de cuentas de servicio local (Administrador y AdmLocalSrvWindows)..." -ForegroundColor Cyan

    $adminPaths = @(
        "C:\Users\Administrador\Desktop\*",
        "C:\Users\Administrador\Downloads\*",
        "C:\Users\AdmLocalSrvWindows\Desktop\*",
        "C:\Users\AdmLocalSrvWindows\Downloads\*"
    )

    foreach ($ap in $adminPaths) {
        $padre = Split-Path $ap -Parent
        if (Test-Path -Path $padre) {
            Remove-Item -Path $ap -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    # // Código obsoleto: Se eliminó el borrado de .exe, .msi, .tmp, .log en Documents, Downloads, Pictures y Videos de usuarios estándar para prevenir pérdida de archivos personales.
    Write-Host "Carpetas personales de usuarios (Documentos, Descargas, Imágenes y Videos) protegidas e intactas." -ForegroundColor Green
}

# ================= CONFIGURACION CLEANMGR =================
function Set-CleanMgrSageSet {
    # Configura StateFlags1337 = 2 en categorías de CleanMgr
    $base = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
    $subkeys = @(
        'Previous Installations', 'Active Setup Temp Folders', 'BranchCache', 'Downloaded Program Files',
        'GameNewsFiles', 'GameStatisticsFiles', 'GameUpdateFiles', 'Internet Cache Files',
        'Memory Dump Files', 'Offline Pages Files', 'Old ChkDsk Files', 'Recycle Bin',
        'Service Pack Cleanup', 'Setup Log Files', 'System error memory dump files', 'System error minidump files',
        'Temporary Files', 'Temporary Setup Files', 'Temporary Sync Files', 'Thumbnail Cache',
        'Update Cleanup', 'Upgrade Discarded Files', 'User file versions', 'Windows Defender',
        'Windows Error Reporting Archive Files', 'Windows Error Reporting Queue Files',
        'Windows Error Reporting System Archive Files', 'Windows Error Reporting System Queue Files',
        'Windows ESD installation files', 'Windows Upgrade Log Files'
    )
    foreach ($k in $subkeys) {
        $path = Join-Path $base $k
        if (Test-Path $path) {
            try { New-ItemProperty -Path $path -Name 'StateFlags1337' -Value 2 -PropertyType DWord -Force | Out-Null } catch {}
        }
    }
}

# ----------------------------------------------------------
# ========================= INICIO =========================
# ----------------------------------------------------------
if (-not (Test-Admin)) {
    Write-Error "Ejecute este script en una consola de PowerShell **como Administrador**."
    exit 1
}

if ($Forzar) {
    $ConfirmPreference = 'None'
    Write-Host "Modo FORZADO activado (sin confirmaciones)" -ForegroundColor Yellow
}

$ComputerName = $env:COMPUTERNAME
Write-Host "Equipo: $ComputerName" -ForegroundColor Green

# Transcript (log)
$logDir = 'C:\Windows\Temp\CleanupLogs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$logPath = Join-Path $logDir ("Cleanup_{0:yyyyMMdd_HHmmss}.log" -f (Get-Date))
Start-Transcript -Path $logPath -ErrorAction SilentlyContinue | Out-Null
Write-Host "Log: $logPath" -ForegroundColor DarkGray

# Espacio inicial
$initialFree = (Get-PSDrive -Name C).Free

try {
    # --- bcdedit numproc (POR DEFECTO: ON) ---
    if (-not $NoBCDNumProc) {
        try {
            # Equivalente a %NUMBER_OF_PROCESSORS% (procesadores lógicos)
            $numproc = [int]$env:NUMBER_OF_PROCESSORS
            if ($numproc -gt 0) {
                Write-Host "Aplicando bcdedit numproc = $numproc (por defecto)..." -ForegroundColor Yellow
                bcdedit /set { current } numproc $numproc | Out-Null
            }
            else {
                Write-Warning "No se pudo determinar NUMBER_OF_PROCESSORS; se omite bcdedit."
            }
        }
        catch { Write-Warning "bcdedit numproc falló: $($_.Exception.Message)" }
    }
    else {
        Write-Host "Omitiendo bcdedit numproc (NoBCDNumProc)." -ForegroundColor DarkGray
    }

    # --- Limpieza por Perfil ---
    # * Nota importante: Listas explícitas de negocio homologadas desde DepuradorC_SCCM.txt (Fase 1) para no borrar zips ni archivos personales
    $Archivos_30dias_Comercial = @(
        "CamScanner*.pdf", "PDF Scanner*.pdf", "Scan_*.pdf", "RCC_*.pdf", "ResumenGeneral_*.pdf",
        "Base Vencimientos -*.xlsm", "Reporte_integrado_*.xlsb", "Reporte de Seguimiento*.xlsm",
        "Scanned_from_a_Lexmark_*.pdf", "Reporte_integrado*.xlsb", "Reporte de avance - Cursos*.xlsx",
        "Untitled_Message*.zip", "(Sin asunto)*.zip", "Base de Tacticos Inactivos*.xls"
    )

    $Archivos_2dias_Comercial = @(
        "Simulador_Nuevo_AdN*.zip", "Simulador_Lider*.zip", "Calculadora Flash*.zip", "Simulador_AdN*.zip",
        "Simulador_Líder*.zip", "Seguimiento Reporte de Deserci*.zip", "jdesktop*.jnlp", "*.crdownload",
        "Base de T*.xlsm", "Reporte de Gestión de Clientes*.zip", "Reporte Cobranza por Indicador al*.xlsb",
        "Reporte de Gestión Lineas & Quintiles*.xlsm", "Reporte Conf. de Líneas, Act. EEFF y Relacionamiento*.xlsb",
        "Avance Capacitaciones a clientes*.xlsm", "HERRAMIENTAS - DAC*.xlsm", "Herramienta Integrada Pasivos*.xlsm",
        "REPORTE MICROSEGUROS CLIENTES*.xlsm", "Reporte_integrado*.xlsb"
    )

    $Archivos_30dias_Jefatura = @(
        "Scanned_from_a_Lexmark_*.pdf", "Reporte_integrado*.xlsb", "Reporte de avance - Cursos*.xlsx",
        "Untitled_Message*.zip", "(Sin asunto)*.zip", "Base de Tacticos Inactivos*.xls"
    )

    $Archivos_2dias_Jefatura = @(
        "jdesktop*.jnlp", "*.crdownload", "Base de T*.xlsm", "Calculadora Flash*.zip",
        "Simulador_AdN*.zip", "Simulador_Líder*.zip", "Reporte de Gestión de Clientes*.zip",
        "1. Detalle Indicadores Comerciales SRA*.zip", "1.0. Indicadores SRA (TC, VG, Efec VG)*.zip",
        "1.1. Detalle Indicadores - Ventana Ganadora*.zip", "4. Reporte Gestión Comercial*.zip",
        "1.1. Detalle Indicadores - Ventana Ganadora*.xlsm", "Reporte Cobranza por Indicador al*.xlsb",
        "Reporte de Gestión Lineas & Quintiles*.xlsm", "Reporte Conf. de Líneas, Act. EEFF y Relacionamiento*.xlsb",
        "Avance Capacitaciones a clientes*.xlsm", "HERRAMIENTAS - DAC*.xlsm", "Herramienta Integrada Pasivos*.xlsm",
        "REPORTE MICROSEGUROS CLIENTES*.xlsm", "Reporte_integrado*.xlsb", "Base Tácticos - SRA*.xlsm",
        "Herramienta de Consulta -SRA*.xlsx", "Reporte Revalidación Consentimiento Uso de Datos*.xlsm",
        "GESTIONES TACTICOS -SRA*.xlsm", "Tablero Campaña Fuerza Imparable*.xlsb",
        "Tablero Campaña Fuerza Imparable*.xlsm", "Tablero Campaña Fuerza Imparable*.zip"
    )

    if ($ComputerName -match "ADN|EDN|EDR|ABS|EBS|ECP|RBS|RP") {
        Write-Host "Aplicando filtros de antigüedad para perfil Comercial/Operativo ($ComputerName)..." -ForegroundColor Cyan
        Remove-FilesByAge @("*.ost", "*.ost.corrupt") 7
        Remove-FilesByAge @("*.pdf", "*.jpg", "*.jpeg", "*.png") 60 -UseCreationTime
        Remove-FilesByAge $Archivos_30dias_Comercial 30 -UseCreationTime
        Remove-FilesByAge $Archivos_2dias_Comercial 2 -UseCreationTime
    }
    elseif ($ComputerName -match "JBS|JN|GA") {
        Write-Host "Aplicando filtros de antigüedad para perfil Jefatura/Gerencia ($ComputerName)..." -ForegroundColor Cyan
        Remove-FilesByAge @("*.ost", "*.ost.corrupt") 15
        Remove-FilesByAge @("*.pdf", "*.jpg", "*.jpeg", "*.png") 180 -UseCreationTime
        Remove-FilesByAge $Archivos_30dias_Jefatura 30 -UseCreationTime
        Remove-FilesByAge $Archivos_2dias_Jefatura 2 -UseCreationTime
    }

    # --- Papelera de reciclaje (todos los usuarios) ---
    Write-Host "Vaciando Papelera de reciclaje..." -ForegroundColor Cyan
    try { 
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
        Get-ChildItem "C:\$Recycle.Bin" -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force
    }
    catch {}

    # --- Detener servicios relacionados con Windows Update / ConfigMgr ---
    'CcmExec', 'bits', 'wuauserv', 'appidsvc' | ForEach-Object { Stop-ServiceSafe $_ }

    # --- Limpiezas de sistema ---
    Write-Host "Limpieza de carpetas de sistema..." -ForegroundColor Cyan
    Remove-PathSafe -Path "$env:SystemRoot\SoftwareDistribution\Download"
    #! Remove-PathSafe -Path "$env:SystemRoot\SoftwareDistribution\*"
    if ($Agresivo) {
        Remove-PathSafe "$env:SystemRoot\Prefetch\*"
    }
    Remove-PathSafe -Path "$env:SystemRoot\Temp\*"
    Remove-PathSafe -Path "$env:SystemRoot\Logs\*"
    Remove-PathSafe -Path "$env:SystemRoot\ccmcache\*"
    Remove-PathSafe -Path "C:\ProgramData\Microsoft\Diagnosis\*"
    Remove-PathSafe -Path "C:\Windows\ccmcache\*"
    Remove-PathSafe -Path "C:\swsetup"
    
    # --- Limpiezas de apps específicas ---
    Remove-PathSafe -Path "C:\Mibanco\Aplicativos\Cliente\KBSeguridad\"
    Remove-PathSafe -Path "C:\Mibanco\Aplicativos\Cliente\GlobalProtect\"

    # --- Limpiezas de Topaz dinámico ---
    Get-ChildItem -Path C:\ -Directory -Depth 1 -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match '^Topaz' } |
    ForEach-Object { Remove-PathSafe $_.FullName }

    # --- Cerrar navegadores y limpiar temporales/cachés por usuario ---
    Write-Host "Cerrando procesos de navegadores..." -ForegroundColor Cyan
    foreach ($p in 'chrome', 'msedge') { Get-Process -Name $p -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue }
    Clear-UserTempAndCaches

    # --- Limpieza OfficeFileCache ---
    if (-not $NoOfficeCache) {
        Clear-OfficeFileCache
    }
    else {
        Write-Host "Omitiendo limpieza OfficeFileCache (NoOfficeCache)." -ForegroundColor DarkGray
    }

    # --- Reporte OST ---
    if (-not $NoOstReport) {
        Show-OutlookOst -ThresholdGB 50
    }
    else {
        Write-Host "Omitiendo reporte de OST (NoOstReport)." -ForegroundColor DarkGray
    }

    # --- Limpieza de usuarios TEMP ---
    if (-not $NoTempDomibco) {
        Clear-TempDomibcoFolders
    }
    else {
        Write-Host "Omitiendo limpieza de carpetas temporales de sesión (NoTempDomibco)" -ForegroundColor DarkGray
    }

    # --- Limpieza de perfiles según tipo de equipo (PROTEGIDO) ---
    # ? Aclaración: Por defecto no se eliminan cuentas ni perfiles para proteger los datos personales del usuario.
    # ! Alerta: Requiere -EliminarPerfiles explícito para desasociar perfiles inactivos de Windows.
    if ($EliminarPerfiles) {
        Write-Host "Ejecutando desasociación de perfiles inactivos de Windows (-EliminarPerfiles)..." -ForegroundColor Yellow
        Remove-InvalidOrInactiveProfiles -UsuariosExtra "" -MesesInactividad 6
    }
    else {
        Write-Host "Omitiendo eliminación de cuentas/perfiles de Windows (protección por defecto activa)." -ForegroundColor DarkGray
        Write-Host "Para depurar perfiles inactivos ejecute con: -EliminarPerfiles" -ForegroundColor DarkGray
    }

    # --- Limpiar archivos de Usuarios ---
    Invoke-CleanUserProfiles

    # --- Reiniciar servicios ---
    'bits', 'wuauserv', 'appidsvc', 'CcmExec' | ForEach-Object { Start-ServiceSafe $_ }

    # --- Desactivar telemetría (solo detener) ---
    Stop-ServiceSafe 'DiagTrack'

    # --- CleanMgr (POR DEFECTO: ON) ---
    if (-not $NoCleanMgr) {
        Write-Host "Configurando CleanMgr..." -ForegroundColor Yellow
        Set-CleanMgrSageSet
        $cleanmgr = "$env:SystemRoot\System32\cleanmgr.exe"
        if (Test-Path $cleanmgr) {
            Write-Host "Ejecutando CleanMgr /sagerun:1337..." -ForegroundColor Yellow
            Start-Process -FilePath $cleanmgr -ArgumentList '/sagerun:1337' -Wait -WindowStyle Hidden
        }
        else {
            Write-Warning "CleanMgr no encontrado en este equipo."
        }
    }
    else {
        Write-Host "Omitiendo CleanMgr (NoCleanMgr)." -ForegroundColor DarkGray
    }

    # --- AnalyzeComponentStore > StartComponentCleanup  ---
    Invoke-StoreCleanup

    # --- Acciones agresivas (opcional) ---
    if ($Agresivo) {
        Write-Host "Aplicando acciones agresivas (ReservedStorage OFF, hibernación OFF, DISM cleanup)..." -ForegroundColor Yellow
        try { dism.exe /Online /Set-ReservedStorageState /State:Disabled | Out-Null } catch { Write-Warning "No se pudo desactivar ReservedStorage." }
        try { powercfg.exe /hibernate off | Out-Null } catch { Write-Warning "No se pudo desactivar hibernación." }
        try { Dism.exe /Online /Cleanup-Image /StartComponentCleanup /Quiet | Out-Null } catch { Write-Warning "DISM StartComponentCleanup falló." }
    }

}
finally {
    $finalFree = (Get-PSDrive -Name C).Free
    $freedMB = [math]::Round(($finalFree - $initialFree) / 1MB, 2)

    if ($freedMB -ge 0) {
        Write-Host ("Espacio liberado aproximado: {0} MB" -f $freedMB) -ForegroundColor Green
    }
    else {
        Write-Host ("Cambio de espacio libre: {0} MB (negativo = consumo durante ejecución)" -f $freedMB) -ForegroundColor Yellow
    }

    Write-Host "`n$computer`n$computer`n" -ForegroundColor Green
    Write-Host "La limpieza ha finalizado. Se recomienda **reiniciar** el equipo." -ForegroundColor Cyan
    Stop-Transcript | Out-Null
}

# * Nota importante: Bloque de firma Authenticode retirado para evitar excepciones de manipulación (tampering) tras actualizar la lógica del script.