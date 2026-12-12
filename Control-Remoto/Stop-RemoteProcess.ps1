param(
    [string]$Hostname,
    [string]$Aplicacion
)

if ([string]::IsNullOrWhiteSpace($Hostname)) {
    $Hostname = Read-Host "Hostname"
}

$ScriptBlock = {
    if ([string]::IsNullOrWhiteSpace($Aplicacion)) {
        $Aplicacion = Read-Host "Aplicacion"
    }

    $Procesos = @(Get-CimInstance Win32_Process |
        Where-Object { $_.Name -like "*$Aplicacion*" } |
        Select-Object -ExpandProperty Name -Unique)

    if ($Procesos) {
        Write-Host "Procesos encontrados:" -ForegroundColor Green

        for ($i = 0; $i -lt $Procesos.Count; $i++) {
            Write-Host "[$($i+1)] $($Procesos[$i])"
        }

        $Seleccion = Read-Host "[?] Seleccione el proceso a finalizar"

        $NombreProceso = $Procesos[[int]$Seleccion - 1]

        Get-Process -Name ($NombreProceso -replace '\.exe$','') |
            Stop-Process -Force

    } else {
        Write-Host "No se encontraron procesos con '$Aplicacion'" -ForegroundColor Yellow
    }
}

if ($Hostname) {
    Invoke-Command -ComputerName $Hostname -ScriptBlock $ScriptBlock -ArgumentList $Aplicacion
} else {
    & $ScriptBlock
}