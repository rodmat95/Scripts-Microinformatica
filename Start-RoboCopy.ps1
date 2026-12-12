# Solicitar rutas
$Origen = Read-Host "Ruta de la carpeta origen"
$DestinoBase = Read-Host "Ruta donde se copiara la carpeta"

# Validar origen
if (-not (Test-Path $Origen -PathType Container)) {
    Write-Host "La carpeta origen no existe." -ForegroundColor Red
    exit 1
}

# Obtener el nombre de la carpeta origen
$NombreCarpeta = Split-Path $Origen -Leaf

# Construir destino final
$DestinoFinal = Join-Path $DestinoBase $NombreCarpeta

# Crear destino si no existe
if (-not (Test-Path $DestinoFinal)) {
    New-Item -ItemType Directory -Path $DestinoFinal -Force | Out-Null
}

# Archivo de log
$Log = Join-Path $env:TEMP "Robocopy_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"

# Copiar contenido
robocopy $Origen $DestinoFinal /E /R:2 /W:2 /NDL /LOG:$Log /TEE

# Guardar código de salida antes de ejecutar más comandos
$RC = $LASTEXITCODE

Write-Host ""
Write-Host "Copia completada." -ForegroundColor Green
Write-Host "Log: $Log"