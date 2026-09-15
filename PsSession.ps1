param (
    [string]$ComputerName
)

if (-not $ComputerName) {
    $ComputerName = Read-Host "Ingrese el nombre del equipo"
}

# Configurar TrustedHosts para aceptar cualquier destino (solo se necesita una vez)
Set-Item WSMan:\localhost\Client\TrustedHosts -Value '*' -Force

# Credenciales fijas
$user = "EM72647765"
$password = ConvertTo-SecureString "M1b@nC0\\M1c01" -AsPlainText -Force

# Obtener credenciales
# $cred = Get-Credential
# $password = Get-Credential -UserName $user -Message "Proporcione su contraseña" | Select-Object -ExpandProperty Password

# Crear el objeto de credenciales
$cred = New-Object System.Management.Automation.PSCredential ($user, $password)

try {
    # Crear la sesión remota (Negotiate funciona con IP y hostname si TrustedHosts='*')
    $s = New-PSSession -ComputerName $ComputerName -Credential $cred -Authentication Negotiate

    # Obtener nombre real desde el equipo remoto
    $remoteName = Invoke-Command -Session $s -ScriptBlock { $env:COMPUTERNAME }

    # Bienvenida:
    Write-Host "Conectado al equipo: $remoteName" -ForegroundColor Green

    # Entrar en la sesión interactiva
    Enter-PSSession -Session $s
} catch {
    Write-Host "No se pudo conectar al equipo: $ComputerName" -ForegroundColor Red
}