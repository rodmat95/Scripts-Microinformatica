Import-Module PSWritePDF -Force

$folder = Read-Host "Carpeta con PDFs"
if (-not (Test-Path $folder)) { Write-Error "No existe: $folder"; exit 1 }

$pdfs = Get-ChildItem -Path $folder -Filter *.pdf -File | Sort-Object Name
if (-not $pdfs) { Write-Warning "No hay PDFs en $folder"; exit 0 }

$pdfs | ForEach-Object { Write-Host " - $($_.Name)" }
$ok = Read-Host "`n¿Unir en este orden? (S/N)"
if ($ok -notmatch '^[sS]$') { Write-Host "Cancelado."; exit }

$defaultOut = Join-Path $folder 'Unidos.pdf'
$outPath = Read-Host "Archivo de salida (ENTER = $defaultOut)"
if ([string]::IsNullOrWhiteSpace($outPath)) { $outPath = $defaultOut }
if (-not ([IO.Path]::IsPathRooted($outPath))) { $outPath = Join-Path $folder $outPath }

# Asegurar carpeta de salida
$outDir = Split-Path -Parent $outPath
if (-not (Test-Path $outDir)) {
    New-Item -ItemType Directory -Path $outDir -Force | Out-Null
}

# Manejar sobrescritura
if (Test-Path $outPath) {
    $ow = Read-Host "Ya existe $(Split-Path $outPath -Leaf). ¿Sobrescribir? (S/N)"
    if ($ow -notmatch '^[sS]$') { Write-Host "Cancelado."; exit }
    Remove-Item $outPath -Force
}

# Unir
try {
    Merge-PDF -InputFile $pdfs.FullName -OutputFile $outPath -Verbose
    if (-not (Test-Path $outPath)) { throw "No se generó el PDF de salida." }
    Write-Host "`n✅ PDF creado: $outPath" -ForegroundColor Green
}
catch {
    Write-Error "Falló la unión: $($_.Exception.Message)"
}