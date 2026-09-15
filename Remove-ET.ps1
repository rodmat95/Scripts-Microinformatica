# Solicitar el nombre del equipo o IP
$remote = Read-Host "Ingrese el nombre o IP del equipo remoto"

Invoke-Command -ComputerName $remote -ScriptBlock {
    # 1) Obtener todas las impresoras cuyo Name comience con ET
    $printers = Get-Printer -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "ET*" }

    if (-not $printers) {
        Write-Host "[INFO] No se encontraron impresoras cuyo nombre comience con 'ET'." -ForegroundColor Yellow
        return
    }

    Write-Host "------------------------------------------------------------"
    Write-Host ("[INICIO] Impresoras detectadas con prefijo 'ET': {0}" -f ($printers.Name -join ", ")) -ForegroundColor Cyan
    Write-Host "------------------------------------------------------------"

    foreach ($printer in $printers) {
        $name = $printer.Name        
        Write-Host ""
        Write-Host ("[PROCESO] Impresora: {0}" -f $name) -ForegroundColor Cyan

        # 2) Eliminar la cola
        try {
            Remove-Printer -Name $name -ErrorAction Stop
            Write-Host ("   [OK] Cola de impresión eliminada: {0}" -f $name) -ForegroundColor Green
        } catch {
            Write-Warning ("   [ADVERTENCIA] No se pudo eliminar la cola '{0}': {1}" -f $name, $_.Exception.Message)
        }

        # 3) Buscar PnP (incluye fantasmas) cuyo FriendlyName contenga EXACTAMENTE el nombre de la impresora
        $pattern = "*$name*"
        $devices = Get-PnpDevice -PresentOnly:$false -ErrorAction SilentlyContinue |
                   Where-Object { $_.FriendlyName -like $pattern }

        if ($devices) {
            Write-Host ("   [INFO] Dispositivos PnP asociados a '{0}':" -f $name) -ForegroundColor Yellow

            # Mostrar InstanceId completo (Format-List evita truncado)
            $devices | Select-Object Class, FriendlyName, InstanceId | Format-List

            foreach ($d in $devices) {
                Write-Host ("   [ACCION] Eliminando dispositivo PnP: {0}" -f $d.FriendlyName)

                # Deshabilitar (si aplica; no falla si ya está ausente)
                Disable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction SilentlyContinue

                # Quitar el dispositivo por InstanceId
                pnputil /remove-device "$($d.InstanceId)" | Out-Host
            }
        } else {
            Write-Host ("   [INFO] No se encontraron dispositivos PnP asociados a '{0}'." -f $name) -ForegroundColor Yellow
        }
        
        Write-Host ("[FIN] Impresora procesada: {0}" -f $name) -ForegroundColor DarkCyan
    }

    Write-Host ""
    Write-Host "[COMPLETADO] Operación finalizada." -ForegroundColor Green
}


<#
# Ejecucion Local

# 1) Obtener todas las impresoras cuyo Name comience con ET
$printers = Get-Printer -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "ET*" }

if (-not $printers) {
    Write-Host "No se encontró ninguna impresora cuyo nombre comience con 'ET*'."
    return
}

foreach ($printer in $printers) {
    $name = $printer.Name
    Write-Host "`n==> Procesando impresora: $name" -ForegroundColor Cyan

    # 2) Eliminar la cola
    try {
        Remove-Printer -Name $name -ErrorAction Stop
        Write-Host "   - Cola eliminada: $name" -ForegroundColor Green
    } catch {
        Write-Warning "   - No se pudo eliminar la cola '$name': $($_.Exception.Message)"
    }

    # 3) Buscar PnP (incluye fantasmas) cuyo FriendlyName contenga EXACTAMENTE el nombre de la impresora
    $pattern = "*$name*"
    $devices = Get-PnpDevice -PresentOnly:$false -ErrorAction SilentlyContinue |
               Where-Object { $_.FriendlyName -like $pattern }

    if ($devices) {
        # Mostrar InstanceId completo (Format-List evita truncado)
        $devices | Select-Object Class, FriendlyName, InstanceId | Format-List

        foreach ($d in $devices) {
            Write-Host "   - Eliminando PnP: $($d.FriendlyName)"

            # Deshabilitar (si aplica; no falla si ya está ausente)
            Disable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction SilentlyContinue

            # Quitar el dispositivo por InstanceId
            pnputil /remove-device "$($d.InstanceId)" | Out-Host
        }
    } else {
        Write-Host "   - No se encontraron PnP asociados específicamente a '$name'."
    }
}

Write-Host "`nListo."
#>