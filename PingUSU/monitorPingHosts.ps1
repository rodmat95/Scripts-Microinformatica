# Lista fija de hosts
$hosts = @(
    "P12USU02",
    "10.30.20.21", #P12USU03
    "P12USU04",
    "P12USU06",
    "P12USU05",
    "P12USU09",
    "P12USU10",
    "P12USU17"
)

Write-Host "Monitoreo de ping iniciado... (Ctrl + C para detener)" -ForegroundColor Cyan

while ($true) {
    Clear-Host
    Write-Host "Resultados - $(Get-Date)" -ForegroundColor Yellow

    foreach ($h in $hosts) {
		# Detectar si es IP
		$isIP = [System.Net.IPAddress]::TryParse($h, [ref]$null)
		
        # Realiza 4 pings
        $result = Test-Connection -ComputerName $h -Count 4 -ErrorAction SilentlyContinue

        if ($result) {
			# Calcula IP y Promedio
            $ip = $result[0].IPv4Address.IPAddressToString
            $avg = ($result | Measure-Object -Property ResponseTime -Average).Average
            
			if ($isIP) {
                # Si es IP → buscar Hostname
                try {
					$resolvedHost = ([System.Net.Dns]::GetHostEntry($h).HostName).Split(".")[0]
                }
                catch {
                    $resolvedHost = "HOST NO RESUELTO"
                }
				Write-Host "$h --> ONLINE | HOST: $resolvedHost | Promedio: $([math]::Round($avg,2)) ms" -ForegroundColor Green
            }
            else {
                # Si es Hostname → mostrar IP
                Write-Host "$h --> ONLINE | IP: $ip | Promedio: $([math]::Round($avg,2)) ms" -ForegroundColor Green
            }
        }
        else {
            Write-Host "$h --> SIN RESPUESTA" -ForegroundColor Red
        }
    }
    Start-Sleep -Seconds 1
}