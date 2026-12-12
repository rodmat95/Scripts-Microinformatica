$pfxPath = Join-Path $PSScriptRoot "vpnuser2026.pfx"
$passFile = Join-Path $PSScriptRoot "Clave 1.txt"

if (!(Test-Path $pfxPath)) {
    Write-Error "No existe el PFX: $pfxPath"
    exit 1
}

if (!(Test-Path $passFile)) {
    Write-Error "No existe el archivo de contraseña: $passFile"
    exit 1
}

try {
    $password = ConvertTo-SecureString (
        (Get-Content $passFile -Raw).Trim()
    ) -AsPlainText -Force

    $cert = Import-PfxCertificate `
        -FilePath $pfxPath `
        -CertStoreLocation "Cert:\LocalMachine\My" `
        -Password $password `
        -Exportable `
        -ErrorAction Stop

    Write-Host "Certificado importado correctamente." -ForegroundColor Green
    Write-Host "Thumbprint: $($cert.Thumbprint)"
    Write-Host "Subject: $($cert.Subject)"
}
catch {
    Write-Error "Error al importar el certificado: $($_.Exception.Message)"
    exit 1
}