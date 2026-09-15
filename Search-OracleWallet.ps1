# Lista de equipos
$Equipos = @(
	"V12NEGGIA01"
	
)

$Resultados = @()

foreach ($Equipo in $Equipos) {

    try {
        # Obtener discos fijos
        $Discos = Get-CimInstance -ClassName Win32_LogicalDisk -ComputerName $Equipo `
                    -Filter "DriveType = 3" |
                  Select-Object -ExpandProperty DeviceID
    }
    catch {
        Write-Warning "No se pudo obtener discos de $Equipo"
        continue
    }

    foreach ($Disco in $Discos) {

        $DiscoAdmin = $Disco.Replace(":", "$")
        $RootPath   = "\\$Equipo\$DiscoAdmin"

        try {
            # Buscar carpetas en raíz que empiecen con "Oracle"
            $OracleDirs = Get-ChildItem -Path $RootPath -Directory -Filter "Oracle*" -ErrorAction Stop
        }
        catch {
            continue
        }

        foreach ($Dir in $OracleDirs) {

            $OracleHome = $Dir.FullName
            $WalletPath = Join-Path $OracleHome "wallet"
            $SetupExe   = Join-Path $OracleHome "product\19.0.0\client_1\setup.exe"

            $TieneWallet = Test-Path $WalletPath
            $TieneSetup  = Test-Path $SetupExe

            $Resultados += [PSCustomObject]@{
                Equipo           = $Equipo
                Disco            = $Disco
                CarpetaOracle    = $Dir.Name
                OracleHome       = $OracleHome
                WalletExiste     = $TieneWallet
                Setup19cExiste   = $TieneSetup
                OracleCorrecto   = ($TieneWallet -and $TieneSetup)
            }
        }
    }
}

# Mostrar resultados
$Resultados |
Group-Object Equipo |
ForEach-Object {

    Write-Host "`n==================================================" -ForegroundColor DarkGray
    Write-Host " EQUIPO: $($_.Name)" -ForegroundColor Cyan
    Write-Host "==================================================" -ForegroundColor DarkGray

    # Mostrar todas las carpetas Oracle encontradas
    $_.Group |
        Select-Object Disco, CarpetaOracle, WalletExiste, Setup19cExiste, OracleCorrecto |
        Format-Table -AutoSize

    # Obtener la ruta correcta
	$Correctos = $_.Group | Where-Object OracleCorrecto

	if ($Correctos.Count -eq 1) {

		$Ruta = "$($_.Name)\$($Correctos[0].Disco)\$($Correctos[0].CarpetaOracle)"

		Write-Host "`nRuta Oracle correcta:" -ForegroundColor Green
		Write-Host $Ruta -ForegroundColor Yellow
	}
	elseif ($Correctos.Count -gt 1) {

		Write-Host "`n⚠ ATENCIÓN: Se encontraron MULTIPLES rutas Oracle correctas" -ForegroundColor Yellow

		foreach ($C in $Correctos) {
			Write-Host "$($_.Name)\$($C.Disco)\$($C.CarpetaOracle)" -ForegroundColor Cyan
		}
	}
	else {
		Write-Host "`nRuta Oracle correcta:" -ForegroundColor Red
		Write-Host "NO SE ENCONTRÓ wallet + setup.exe" -ForegroundColor Red
	}
}