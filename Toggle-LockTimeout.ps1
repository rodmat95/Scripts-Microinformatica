Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "    CONTROL DE BLOQUEO POR INACTIVIDAD    " -ForegroundColor Yellow
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""

$Accion = Read-Host "Accion [A]ctivar o [D]esactivar"

switch ($Accion.ToUpper()) {

    "A" {
        Write-Host ""
        Write-Host "Activando bloqueo por inactividad (15 minutos)..." -ForegroundColor Yellow

        Set-ItemProperty "HKCU:\Control Panel\Desktop" -Name DelayLockInterval -Value 384

        Set-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name InactivityTimeoutSecs -Value 384

        $Estado = "ACTIVADO"
    }

    "D" {
        Write-Host ""
        Write-Host "Desactivando bloqueo por inactividad..." -ForegroundColor Yellow

        Set-ItemProperty "HKCU:\Control Panel\Desktop" -Name DelayLockInterval -Value 0

        Set-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name InactivityTimeoutSecs -Value 0

        $Estado = "DESACTIVADO"
    }

    Default {
        Write-Host ""
        Write-Host "Opcion no valida." -ForegroundColor Red
        exit
    }
}

$DelayLockInterval = (Get-ItemProperty "HKCU:\Control Panel\Desktop").DelayLockInterval
$InactivityTimeoutSecs = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System").InactivityTimeoutSecs

Write-Host ""
Write-Host "==========================================" -ForegroundColor Green
Write-Host "             RESULTADO FINAL              " -ForegroundColor Green
Write-Host "==========================================" -ForegroundColor Green
Write-Host ""
Write-Host ("Estado                : {0}" -f $Estado) -ForegroundColor White
Write-Host ("DelayLockInterval     : {0}" -f $DelayLockInterval) -ForegroundColor Cyan
Write-Host ("InactivityTimeoutSecs : {0}" -f $InactivityTimeoutSecs) -ForegroundColor Cyan
Write-Host ""

if ($DelayLockInterval -eq 384 -or $InactivityTimeoutSecs -eq 384) {
    Write-Host "Bloqueo configurado en 15 minutos." -ForegroundColor Yellow
}
else {
    Write-Host "Bloqueo por inactividad deshabilitado." -ForegroundColor Green
}