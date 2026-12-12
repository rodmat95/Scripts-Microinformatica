Invoke-Command -ComputerName (Read-Host "Hostname") -ScriptBlock {
    Write-Host "Equipo: $env:COMPUTERNAME"

    $Recovery = (Get-BitLockerVolume -MountPoint C:).KeyProtector |
                Where-Object {$_.KeyProtectorType -eq 'RecoveryPassword'}

    foreach ($KP in $Recovery) {
        Write-Host "ID: $($KP.KeyProtectorId)"
        Write-Host "Clave: $($KP.RecoveryPassword)"
    }

    Write-Host "`nForzando recuperación:"
    manage-bde -forcerecovery C:

    Write-Host "`nProtectores restantes:"
    (Get-BitLockerVolume -MountPoint C:).KeyProtector |
        Select-Object KeyProtectorType, KeyProtectorId

    Restart-Computer -Force
}