param(
    [string]$Hostname,
    [string]$User
)

if ([string]::IsNullOrWhiteSpace($Hostname)) { 
    $Hostname = Read-Host "Hostname" 
}

if ([string]::IsNullOrWhiteSpace($User)) { 
    $User = Read-Host "Usuario" 
}

# Definir Usuarios
$Users = @{
    "Adm" = @{
        User = ".\AdmLocalSrvWindows"
        Pswd = "C:\Users\em72647765\Documents\AdmLocalSrvWindows"
    }

    "EM" = @{
        User = "DOMIBCO\EM72647765"
        Pswd = "C:\Users\em72647765\Documents\EM72647765"
    }
}

if (-not $Users.ContainsKey($User)) {
    throw "Usuario no definido"
}

$Usuario = $Users[$User].User
$PasswordFile = $Users[$User].Pswd

# Cargar la contraseña cifrada
$SecurePassword = Get-Content $PasswordFile | ConvertTo-SecureString

$BSTR = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecurePassword)

try {
    $Password = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($BSTR)
}
finally {
    [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($BSTR)
}

# Iniciar RDP
cmdkey /generic:TERMSRV/$Hostname /user:$Usuario /pass:$Password
Start-Process mstsc.exe -ArgumentList "/v:$Hostname"