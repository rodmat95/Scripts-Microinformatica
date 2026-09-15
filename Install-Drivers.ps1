# Ruta de la carpeta con los .exe (modifica si quieres apuntar a otra ruta)
$Carpeta = "C:\Drivers"

# Argumentos silenciosos por defecto (ajústalos según cada instalador)
# Algunos usan /S, otros /silent, /qn, /verysilent, etc.
$ArgsPorDefecto = "/S"

# Archivo de log
$Log = Join-Path $Carpeta "instalacion_drivers.log"
"==== Inicio: $(Get-Date) ====" | Out-File -FilePath $Log -Encoding utf8

# Obtener .exe solamente en la carpeta (no recursivo). Usa -Recurse para incluir subcarpetas.
Get-ChildItem -Path $Carpeta -Filter *.exe -File | ForEach-Object {
    $exe = $_.FullName
    "Ejecutando: $exe" | Tee-Object -FilePath $Log -Append

    # Inicia el proceso y espera a que termine
    $process = Start-Process -FilePath $exe -ArgumentList $ArgsPorDefecto -PassThru -Wait -WindowStyle Hidden
    $exit = $process.ExitCode

    "ExitCode: $exit" | Tee-Object -FilePath $Log -Append
    if ($exit -ne 0) {
        "⚠️ Error instalando $exe (ExitCode $exit)" | Tee-Object -FilePath $Log -Append
    } else {
        "✅ Instalado OK: $exe" | Tee-Object -FilePath $Log -Append
    }
}

"==== Fin: $(Get-Date) ====" | Out-File -FilePath $Log -Append -Encoding utf8