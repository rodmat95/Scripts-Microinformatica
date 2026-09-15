$Equipos = @(
	"V12TSPSQS02"
	"V12TSPSQS01"
	"V12SOCSTI02"
	"V12SOCSRV07"
	"V12SOCSRV05"
	"V12SOCSRV03"
	"V12SOCSON02"
	"V12SOCSON01"
	"V12SOCSMC01"
	"V12SOCSDT02"
	"V12SOCSDT01"
	"V12SOCOPE03"
	"V12SOCOPE02"
	"V12SOCOPE01"
	"V12SOCMDP01"
	"V12SOCGYC03"
	"V12SOCGDP02"
	"V12SOCGDP01"
	"V12SOCGDE01"
	"V12SOCDGD01"
	"V12SOCCYT01"
	"V12SOCCGS02"
	"V12SOCCGS01"
	"V12SOCCCS04"
	"V12SOCBDD06"
	"V12SOCBDD05"
	"V12SOCBDD04"
	"V12SOCBDD02"
	"V12RIETIR03"
	"V12RIESCR02"
	"V12RIESAP01"
	"V12RIERDT01"
	"V12RIEPYP02"
	"V12RIEPYP01"
	"V12RIEPGR02"
	"V12RIEPGR01"
	"V12RIEPFT01"
	"V12RIEPDC01"
	"V12RIEGIC02"
	"V12RIEECP01"
	"V12PRO19"
	"V12PRO17"
	"V12POCPBI01"
	"V12OPE01"
	"V12NEGTCT01"
	"V12NEGODN01"
	"V12NEGMCA01"
	"V12NEGGIA02"
	"V12NEGDDN01"
	"V12NEG05"
	"V12NEG03"
	"V12NEG02"
	"V12MKTSEG01"
	"V12MKTSBC01"
	"V12MKTRDC01"
	"V12MKTPLC01"
	"V12MKTPIN01"
	"V12MKTPAC01"
	"V12MKTGPR01"
	"V12MKTCRM01"
	"V12MKTCPC01"
	"V12MKTCDC01"
	"V12GGIIAA07"
	"V12GGIIAA01"
	"V12GGAEDC01"
	"V12GDHPGI01"
	"V12GDHPDP01"
	"V12GDHEYD01"
	"V12GDHADG01"
	"V12FINTMC01"
	"V12FINGIF01"
	"V12FINGDB01"
)

foreach ($Equipo in $Equipos) {

    Write-Host "`n========================================" -ForegroundColor DarkGray
    Write-Host " EQUIPO: $Equipo" -ForegroundColor Cyan
    Write-Host "========================================" -ForegroundColor DarkGray

    Invoke-Command -ComputerName $Equipo -ScriptBlock {

        Write-Host "[INFO] Cerrando procesos Visual Studio..." -ForegroundColor Yellow

        $ProcesosVS = @(
            "devenv"
            "VSIXInstaller"
            "ServiceHub*"
            "MSBuild"
            "dotnet"
            "vstest"
        )

        foreach ($Proceso in $ProcesosVS) {
            Get-Process -Name $Proceso -ErrorAction SilentlyContinue |
                Stop-Process -Force -ErrorAction SilentlyContinue
        }

        Start-Sleep 5

        # ✅ MÉTODO DEFINITIVO PARA VS 2017 ANTIGUO
        $Installer = "C:\Program Files (x86)\Microsoft Visual Studio\Installer\vs_installer.exe"

        if (-not (Test-Path $Installer)) {
            Write-Host "[ERROR] vs_installer.exe no encontrado" -ForegroundColor Red
            return
        }

        Write-Host "[INFO] Ejecutando desinstalación FORZADA TOTAL (vs_installer.exe)..." -ForegroundColor Yellow

        & $Installer uninstall --all --quiet --wait --norestart

        Start-Sleep 30

        # Validación FINAL
        $VsWhere = "C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe"

        if (Test-Path $VsWhere) {
            $VS = & $VsWhere -products * -all
            if ($VS) {
                Write-Host "[ERROR] Aún quedan restos de Visual Studio detectados" -ForegroundColor Red
            }
            else {
                Write-Host "[OK] Visual Studio ELIMINADO COMPLETAMENTE" -ForegroundColor Green
            }
        }
        else {
            Write-Host "[OK] Visual Studio eliminado junto con el Installer" -ForegroundColor Green
        }
    }
}