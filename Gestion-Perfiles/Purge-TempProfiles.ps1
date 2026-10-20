# ==============================================================================
# PURGA DE PERFILES TEMPORALES, RESCATE EN REGISTRO Y DIAGNÓSTICO BOTTOM-UP
# ==============================================================================

# * Requiere privilegios elevados de Administrador
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "`n[ERROR FATAL] Este script debe ejecutarse con privilegios de Administrador.`n" -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "    RESCATE DE PERFILES EN REGISTRO Y PURGA PROFUNDA DE PERFILES TEMPORALES" -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host ""

# * ==============================================================================
# * 0. DETECTOR DE PROCESOS BLOQUEANTES (WINDOWS RESTART MANAGER API)
# * ==============================================================================
if (-not ([System.Management.Automation.PSTypeName]'FileLockDetector').Type) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;

public class FileLockDetector {
    [StructLayout(LayoutKind.Sequential)]
    struct RM_UNIQUE_PROCESS {
        public int dwProcessId;
        public System.Runtime.InteropServices.ComTypes.FILETIME ProcessStartTime;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    struct RM_PROCESS_INFO {
        public RM_UNIQUE_PROCESS Process;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)]
        public string strAppName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)]
        public string strServiceShortName;
        public int ApplicationType;
        public uint AppStatus;
        public uint TSSessionId;
        [MarshalAs(UnmanagedType.Bool)]
        public bool bRestartable;
    }

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    static extern int RmStartSession(out uint pSessionHandle, int dwSessionFlags, string strSessionKey);

    [DllImport("rstrtmgr.dll")]
    static extern int RmEndSession(uint pSessionHandle);

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    static extern int RmRegisterResources(uint pSessionHandle, uint nFiles, string[] rgsFilenames,
        uint nApplications, [In] RM_UNIQUE_PROCESS[] rgApplications, uint nServices, string[] rgsServiceNames);

    [DllImport("rstrtmgr.dll")]
    static extern int RmGetList(uint pSessionHandle, out uint pnProcInfoNeeded, ref uint pnProcInfo,
        [In, Out] RM_PROCESS_INFO[] rgAffectedApps, ref uint lpdwRebootReasons);

    public static List<string> GetLockingProcesses(string path) {
        uint handle;
        string key = Guid.NewGuid().ToString();
        List<string> result = new List<string>();

        int res = RmStartSession(out handle, 0, key);
        if (res != 0) return result;

        try {
            string[] resources = new string[] { path };
            res = RmRegisterResources(handle, (uint)resources.Length, resources, 0, null, 0, null);
            if (res != 0) return result;

            uint pnProcInfoNeeded = 0;
            uint pnProcInfo = 0;
            uint lpdwRebootReasons = 0;

            res = RmGetList(handle, out pnProcInfoNeeded, ref pnProcInfo, null, ref lpdwRebootReasons);
            if (res == 234) { // ERROR_MORE_DATA
                RM_PROCESS_INFO[] processInfo = new RM_PROCESS_INFO[pnProcInfoNeeded];
                pnProcInfo = pnProcInfoNeeded;

                res = RmGetList(handle, out pnProcInfoNeeded, ref pnProcInfo, processInfo, ref lpdwRebootReasons);
                if (res == 0) {
                    for (int i = 0; i < pnProcInfo; i++) {
                        string procName = processInfo[i].strAppName;
                        int pid = processInfo[i].Process.dwProcessId;
                        try {
                            Process p = Process.GetProcessById(pid);
                            procName = p.ProcessName;
                        } catch { }
                        result.Add(string.Format("{0} (PID: {1})", procName, pid));
                    }
                }
            }
        } finally {
            RmEndSession(handle);
        }
        return result;
    }
}
"@ -ErrorAction SilentlyContinue
}

$profileListPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList"
$basePath = "C:\Users"

$totalSalvados = 0
$totalClavesPurgadas = 0
$totalCarpetasEliminadas = 0

$reporteCarpetasResiduos = New-Object System.Collections.Generic.List[PSCustomObject]
$reporteElementosBloqueados = New-Object System.Collections.Generic.List[PSCustomObject]

# * ==============================================================================
# * 1. RESPALDO PREVENTIVO DEL REGISTRO (.REG)
# * ==============================================================================
$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$backupDir = "C:\Windows\Temp"
if (-not (Test-Path $backupDir)) { $backupDir = $env:TEMP }
$backupFile = Join-Path -Path $backupDir -ChildPath "ProfileList_Backup_$timestamp.reg"

Write-Host "[*] Creando respaldo preventivo del registro..." -ForegroundColor Gray
$regExport = Start-Process reg.exe -ArgumentList "export `"HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList`" `"$backupFile`" /y" -PassThru -Wait -WindowStyle Hidden

if ($regExport.ExitCode -eq 0 -and (Test-Path $backupFile)) {
    Write-Host "  [+] Respaldo generado con éxito:" -ForegroundColor Green
    Write-Host "      $backupFile" -ForegroundColor DarkGray
}
else {
    Write-Host "  [!] Advertencia: No se pudo generar el archivo de respaldo .reg." -ForegroundColor Yellow
}

# * ==============================================================================
# * 2. RESCATE DE PERFILES LEGÍTIMOS BLOQUEADOS CON '.BAK' EN EL REGISTRO
# * ==============================================================================
Write-Host "`n[*] Analizando ProfileList para rescatar perfiles legítimos (.bak)..." -ForegroundColor Cyan

$subclavesBak = Get-ChildItem -Path $profileListPath -ErrorAction SilentlyContinue |
Where-Object { $_.PSChildName -like "*.bak" }

if ($subclavesBak) {
    foreach ($itemBak in $subclavesBak) {
        $sidBak = $itemBak.PSChildName
        $sidOriginal = $sidBak.Substring(0, $sidBak.Length - 4)
        $pathReal = $itemBak.GetValue('ProfileImagePath')

        Write-Host "  [!] Se detectó perfil bloqueado: $sidBak" -ForegroundColor Yellow
        Write-Host "      Ruta legítima original: $pathReal" -ForegroundColor DarkGray

        # 1. Comprobar si existe la clave temporal activa sin '.bak'
        $activeKeyPath = "$profileListPath\$sidOriginal"
        if (Test-Path $activeKeyPath) {
            $activeProfilePath = (Get-ItemProperty -Path $activeKeyPath -ErrorAction SilentlyContinue).ProfileImagePath
            Write-Host "      - Eliminando clave temporal activa conflictiva ($sidOriginal -> $activeProfilePath)..." -ForegroundColor Gray
            Remove-Item -Path $activeKeyPath -Recurse -Force -ErrorAction SilentlyContinue
            $totalClavesPurgadas++
        }

        # 2. Renombrar la clave .bak devolviéndole su nombre legítimo
        try {
            Rename-Item -Path $itemBak.PSPath -NewName $sidOriginal -Force -ErrorAction Stop
            
            # * Nota importante: Restablecer banderas State y RefCount a 0 para asegurar carga limpia
            Set-ItemProperty -Path "$profileListPath\$sidOriginal" -Name "State" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue
            Set-ItemProperty -Path "$profileListPath\$sidOriginal" -Name "RefCount" -Value 0 -Type DWord -Force -ErrorAction SilentlyContinue

            Write-Host "      [+] PERFIL SALVADO: Clave restaurada a $sidOriginal (State=0, RefCount=0)." -ForegroundColor Green
            $totalSalvados++
        }
        catch {
            Write-Host "      [!] Error al restaurar la clave $($sidBak): $($_.Exception.Message)" -ForegroundColor Red
        }
    }
}
else {
    Write-Host "  [*] No se encontraron perfiles bloqueados con extensión '.bak' en el registro." -ForegroundColor DarkGray
}

# * ==============================================================================
# * 3. PURGA DE CLAVES TEMPORALES HUÉRFANAS EN EL REGISTRO
# * ==============================================================================
Write-Host "`n[*] Buscando claves temporales huérfanas en el registro..." -ForegroundColor Cyan

$sidsExcluidos = @('S-1-5-18', 'S-1-5-19', 'S-1-5-20')

$clavesPerfil = Get-ChildItem -Path $profileListPath -ErrorAction SilentlyContinue |
Where-Object { $_.PSChildName -notin $sidsExcluidos }

foreach ($clave in $clavesPerfil) {
    $imgPath = $clave.GetValue('ProfileImagePath')
    $nombreCarpeta = if ($imgPath) { Split-Path -Path $imgPath -Leaf } else { '' }

    if ($nombreCarpeta -match '^TEMP(\..*)?$') {
        Write-Host "  [!] Clave huérfana detectada: $($clave.PSChildName) -> $imgPath" -ForegroundColor Yellow
        try {
            Remove-Item -Path $clave.PSPath -Recurse -Force -ErrorAction Stop
            Write-Host "      [+] Clave temporal eliminada del registro exitosamente." -ForegroundColor Green
            $totalClavesPurgadas++
        }
        catch {
            Write-Host "      [!] No se pudo eliminar la clave del registro: $($_.Exception.Message)" -ForegroundColor Red
        }
    }
}

# * ==============================================================================
# * 4. PURGA FÍSICA EN DISCO: INTENTO DIRECTO Y RUTINA PROFUNDA BOTTOM-UP
# * ==============================================================================
Write-Host "`n[*] Evaluando carpetas de perfiles temporales en $basePath..." -ForegroundColor Cyan

$folders = Get-ChildItem -Path $basePath -Directory -ErrorAction SilentlyContinue |
Where-Object { $_.Name -match '^TEMP(\..*)?$' }

if ($folders) {
    foreach ($folder in $folders) {
        Write-Host "`n  --> Procesando: $($folder.FullName)" -ForegroundColor Cyan

        $eliminadoDirecto = $false

        # * Paso A: Intento Rápido de Eliminación Directa
        try {
            Remove-Item -LiteralPath $folder.FullName -Recurse -Force -ErrorAction Stop
            Write-Host "      [+] Eliminada completamente en pasada directa." -ForegroundColor Green
            $totalCarpetasEliminadas++
            $eliminadoDirecto = $true
        }
        catch {
            Write-Warning "      [!] Bloqueo detectado al eliminar carpeta raíz: $($_.Exception.Message)"
        }

        # * Paso B: Rutina Profunda Bottom-Up (Solo si falló la eliminación directa)
        if (-not $eliminadoDirecto -and (Test-Path -LiteralPath $folder.FullName)) {
            Write-Host "      [*] Iniciando eliminación profunda Bottom-Up (desde el archivo más interno hacia afuera)..." -ForegroundColor Yellow

            # Obtener todos los elementos ordenados por longitud de ruta descendente (los más profundos primero)
            $elementos = Get-ChildItem -LiteralPath $folder.FullName -Recurse -Force -ErrorAction SilentlyContinue |
            Sort-Object -Property { $_.FullName.Length } -Descending

            $elementosConFallo = 0

            foreach ($elem in $elementos) {
                if (-not (Test-Path -LiteralPath $elem.FullName)) { continue }

                try {
                    # Si es directorio o archivo, forzar atributos normales si estuviera en ReadOnly
                    if ($elem.Attributes -match 'ReadOnly') {
                        $elem.Attributes = 'Normal'
                    }
                    Remove-Item -LiteralPath $elem.FullName -Force -Recurse -ErrorAction Stop
                }
                catch {
                    $elementosConFallo++
                    $errDesc = $_.Exception.Message

                    # ? Diagnóstico: Identificar qué proceso tiene el archivo retenido
                    $procesosBloqueantes = [FileLockDetector]::GetLockingProcesses($elem.FullName)
                    $strProcesos = if ($procesosBloqueantes -and $procesosBloqueantes.Count -gt 0) {
                        $procesosBloqueantes -join ', '
                    }
                    else {
                        "Proceso no identificado / Retenido por kernel o permisos"
                    }

                    Write-Host "        [BLOQUEO] $($elem.FullName)" -ForegroundColor Red
                    Write-Host "                  Proceso : $strProcesos" -ForegroundColor DarkYellow
                    Write-Host "                  Motivo  : $errDesc" -ForegroundColor DarkGray

                    $reporteElementosBloqueados.Add([PSCustomObject]@{
                            CarpetaRaiz    = $folder.Name
                            RutaBloqueada  = $elem.FullName
                            Tipo           = if ($elem.PSIsContainer) { 'Carpeta' } else { 'Archivo' }
                            ProcesoBloqueo = $strProcesos
                            DetalleError   = $errDesc
                        })
                }
            }

            # * Reintento final de eliminar la carpeta raíz de usuario tras vaciar lo que fue posible
            try {
                Remove-Item -LiteralPath $folder.FullName -Force -Recurse -ErrorAction Stop
                Write-Host "      [+] Carpeta raíz eliminada tras purga profunda Bottom-Up." -ForegroundColor Green
                $totalCarpetasEliminadas++
            }
            catch {
                $restantes = (Get-ChildItem -LiteralPath $folder.FullName -Recurse -Force -ErrorAction SilentlyContinue).Count
                Write-Host "      [!] La carpeta permanece ($restantes elementos retenidos en uso)." -ForegroundColor Red

                $reporteCarpetasResiduos.Add([PSCustomObject]@{
                        Carpeta = $folder.FullName
                        Estado  = if ($restantes -gt 0) { "Parcialmente vacía ($restantes archivos)" } else { "Carpeta vacía pero bloqueada" }
                        Motivo  = $_.Exception.Message
                    })
            }
        }
    }
}
else {
    Write-Host "  [*] No se detectaron carpetas de perfiles temporales en disco." -ForegroundColor DarkGray
}

# * ==============================================================================
# * 5. RESUMEN FINAL Y AUDITORÍA DE BLOQUEOS
# * ==============================================================================
Write-Host ""
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host "                        RESUMEN DE OPERACIÓN                          " -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor Cyan
Write-Host ("Perfiles legítimos salvados en el registro (.bak) : {0}" -f $totalSalvados) -ForegroundColor $(if ($totalSalvados -gt 0) { 'Green' } else { 'Gray' })
Write-Host ("Claves de registro temporales eliminadas          : {0}" -f $totalClavesPurgadas) -ForegroundColor $(if ($totalClavesPurgadas -gt 0) { 'Green' } else { 'Gray' })
Write-Host ("Carpetas temporales eliminadas por completo       : {0}" -f $totalCarpetasEliminadas) -ForegroundColor $(if ($totalCarpetasEliminadas -gt 0) { 'Green' } else { 'Gray' })
Write-Host ("Carpetas que permanecen (en uso o bloqueadas)     : {0}" -f $reporteCarpetasResiduos.Count) -ForegroundColor $(if ($reporteCarpetasResiduos.Count -gt 0) { 'Red' } else { 'Gray' })
Write-Host ("Elementos/archivos específicos con bloqueo activo : {0}" -f $reporteElementosBloqueados.Count) -ForegroundColor $(if ($reporteElementosBloqueados.Count -gt 0) { 'Yellow' } else { 'Gray' })
Write-Host ("Archivo de Respaldo .REG                          : {0}" -f $backupFile) -ForegroundColor DarkGray

# Mostrar tabla de carpetas que quedaron
if ($reporteCarpetasResiduos.Count -gt 0) {
    Write-Host "`n--- CARPETAS RESIDUALES QUE NO SE PUDIERON ELIMINAR ---" -ForegroundColor Red
    $reporteCarpetasResiduos | Format-Table -AutoSize
}

# Mostrar tabla de archivos bloqueados y el proceso responsable
if ($reporteElementosBloqueados.Count -gt 0) {
    Write-Host "--- ARCHIVOS/SUBDIRECTORIOS BLOQUEADOS Y PROCESOS QUE LOS RETIENEN ---" -ForegroundColor Yellow
    $reporteElementosBloqueados | Format-Table CarpetaRaiz, Tipo, ProcesoBloqueo, RutaBloqueada -AutoSize
}

Write-Host "======================================================================`n" -ForegroundColor Cyan

exit 0