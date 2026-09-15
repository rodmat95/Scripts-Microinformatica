$regPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
$svc     = 'wuauserv'
$capName = 'Rsat.ActiveDirectory.DS-LDS.Tools~~~~0.0.1.0'

New-Item 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' -Force | Out-Null
New-Item $regPath -Force | Out-Null

$prev = (Get-ItemProperty -Path $regPath -Name UseWUServer -ErrorAction SilentlyContinue).UseWUServer

try {
    # UseWUServer=0 y reinicio servicio
    Set-ItemProperty -Path $regPath -Name UseWUServer -Type DWord -Value 0
    Try { Stop-Service $svc -Force -ErrorAction Stop } Catch {}
    Start-Sleep -Seconds 2
    Start-Service $svc

    # Instalar RSAT AD DS/LDS
    if ((Get-WindowsCapability -Online -Name $capName).State -ne 'Installed') {
        Add-WindowsCapability -Online -Name $capName -ErrorAction Stop | Out-Null
    }

    # Volver a UseWUServer=1 y reiniciar servicio
    Set-ItemProperty -Path $regPath -Name UseWUServer -Type DWord -Value 1
    Try { Stop-Service $svc -Force -ErrorAction Stop } Catch {}
    Start-Sleep -Seconds 2
    Start-Service $svc

    Write-Host "RSAT AD DS/LDS instalada. Estado: $((Get-WindowsCapability -Online -Name $capName).State)"
} catch {
    # Intentar dejar UseWUServer en 1 incluso ante error
    try {
        Set-ItemProperty -Path $regPath -Name UseWUServer -Type DWord -Value 1
        Try { Stop-Service $svc -Force -ErrorAction Stop } Catch {}
        Start-Sleep -Seconds 2
        Start-Service $svc
    } catch {}

    Write-Error $_.Exception.Message
}