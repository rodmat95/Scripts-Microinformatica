param(
    [string]$Device
)

if ([string]::IsNullOrWhiteSpace($Device)) {
    $Device = Read-Host "Device"
}

$DeviceObj = Get-MgDeviceManagementManagedDevice -Filter "DeviceName eq '$Device'" | Select-Object -First 1

if (-not $DeviceObj) {
    $DeviceObj = Get-MgDeviceManagementManagedDevice -Filter "SerialNumber eq '$Device'" | Select-Object -First 1
}

if ($DeviceObj) {

    [PSCustomObject]@{
        Nombre         = $DeviceObj.DeviceName
        Serie          = $DeviceObj.SerialNumber
        Modelo         = $DeviceObj.Model
    }
} else {
    "Dispositivo no encontrado"
}