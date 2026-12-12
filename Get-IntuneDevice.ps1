param(
    [string]$Nombre,
    [string]$Serie,
    [string]$CambiarUsuario,
    [string]$BitLocker
)

if ($PSBoundParameters.Count -eq 0) {

    $Busqueda = Read-Host "Buscar por (N)ombre o (S)erie"

    switch ($Busqueda.ToUpper()) {
        "N" { $Nombre = Read-Host "Nombre" }
        "S" { $Serie = Read-Host "Serie" }
        default { throw "Opción no válida." }
    }
}

#region Conexiones

function Connect-Modules {

    if (-not (Get-MgContext)) {
        Connect-MgGraph -Scopes `
            "DeviceManagementManagedDevices.Read.All",
            "BitlockerKey.Read.All",
            "Directory.Read.All"
            #"DeviceManagementManagedDevices.ReadWrite.All",
            #"DeviceManagementManagedDevices.PrivilegedOperations.All",
            #"BitlockerKey.ReadBasic.All"
    }

    try {
        Get-AzureADTenantDetail -ErrorAction Stop | Out-Null
    }
    catch {
        Connect-AzureAD
    }
}

#endregion

#region Buscar dispositivo

function Get-DeviceFromIntune {

    param(
        [string]$Nombre,
        [string]$Serie
    )

    if ($Nombre) {
        return Get-MgDeviceManagementManagedDevice `
            -Filter "deviceName eq '$Nombre'"
    }

    if ($Serie) {
        return Get-MgDeviceManagementManagedDevice `
            -Filter "serialNumber eq '$Serie'"
    }
}

#endregion

#region Azure Fallback

function Get-EntraDevice {

    param(
        [string]$DeviceName
    )

    Get-AzureADDevice -SearchString $DeviceName
}

#endregion

#region Salida amigable

function Get-FriendlyDeviceInfo {

    param(
        $ManagedDevice
    )

    if (!$ManagedDevice) {
        Write-Warning "Dispositivo no encontrado."
        return
    }

    $AzureDevice = Get-EntraDevice `
        -DeviceName $ManagedDevice.DeviceName

    [PSCustomObject]@{
        Nombre      = $ManagedDevice.DeviceName
        Serie       = $ManagedDevice.SerialNumber
        Modelo      = $ManagedDevice.Model
        Usuario     = $ManagedDevice.UserDisplayName
        Registrado  = $AzureDevice.LastDirSyncTime
        AzureADId   = $ManagedDevice.AzureAdDeviceId
    }
}

#endregion

#region Usuario primario

function Set-PrimaryUser {

    param(
        $ManagedDevice,
        [string]$NuevoUsuario
    )

    $User = Get-MgUser -Filter "displayName eq '$NuevoUsuario'"

    if (!$User) {
        throw "Usuario no encontrado: $NuevoUsuario"
    }

    $Uri = "https://graph.microsoft.com/beta/deviceManagement/managedDevices/$($ManagedDevice.Id)/users/`$ref"

    $Body = @{
        "@odata.id" = "https://graph.microsoft.com/beta/users/$($User.Id)"
    } | ConvertTo-Json

    try {
        Invoke-MgGraphRequest `
            -Method POST `
            -Uri $Uri `
            -Body $Body `
            -ContentType "application/json"

        Write-Host "Usuario primario actualizado."
    } catch {
        Write-Host "Error al asignar usuario primario:" -ForegroundColor Red
        Write-Host $_.Exception.Message

        return
    }
}

#endregion

#region BitLocker

function Get-BitLockerKeys {

    param(
        [string]$DeviceName
    )

    $ManagedDevice = Get-MgDeviceManagementManagedDevice `
        -Filter "deviceName eq '$DeviceName'"

    if (!$ManagedDevice) {
        throw "Dispositivo no encontrado."
    }

    $Keys = Get-MgInformationProtectionBitlockerRecoveryKey `
        -Filter "deviceId eq '$($ManagedDevice.AzureAdDeviceId)'"

    foreach ($Key in $Keys) {

        $Detail = Invoke-MgGraphRequest `
            -Method GET `
            -Uri "https://graph.microsoft.com/v1.0/informationProtection/bitlocker/recoveryKeys/$($Key.Id)?`$select=key"

        [PSCustomObject]@{
            Equipo = $DeviceName
            KeyId  = $Key.Id
            Clave  = $Detail.key
        }
    }
}

#endregion

Connect-Modules

if ($BitLocker) {
    Get-BitLockerKeys -DeviceName $BitLocker
    return
}

$Device = Get-DeviceFromIntune `
    -Nombre $Nombre `
    -Serie $Serie

if (!$Device) {
    Write-Warning "No se encontró el dispositivo."
    return
}

if ($CambiarUsuario) {
    Set-PrimaryUser `
        -ManagedDevice $Device `
        -NuevoUsuario $CambiarUsuario
}

Get-FriendlyDeviceInfo `
    -ManagedDevice $Device