$csv = "C:\Temp\ReporteJoinAD.csv"

Import-Csv $csv | ForEach-Object {

    $ruta = $_.RutaEvidencia.Trim()

    if ($ruta -and (Test-Path $ruta)) {
		
		$owner = (Get-Acl -Path $ruta).Owner
		$cuenta = ($owner -split '\\')[-1]
		
		try {
			$user = Get-ADUser -Identity $cuenta -Properties DisplayName
			$displayName = $user.DisplayName
			Write-Host ("Ruta: {0,-87} | Propietario: {1}" -f $ruta, $displayName)
		}
		catch {
			Write-Host ("Ruta: {0,-87} | Propietario: {1}" -f $ruta, $owner)
		}
		
        Start-Process explorer.exe $ruta
        Start-Sleep -Milliseconds 500
    }
    else {
        Write-Host "No encontrada: $ruta"
    }
}