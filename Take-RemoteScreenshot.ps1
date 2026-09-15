# Pedir hostname al usuario
$PC = Read-Host "Ingrese el nombre del equipo"

# 1) Obtener usuario activo del remoto
$query = (query user /server:$PC | Select-String "Activo|Active")
if ($null -eq $query) { Write-Host "No hay usuario activo"; exit }
$user = ($query.ToString().Trim() -replace ">", "").Split(" ", [System.StringSplitOptions]::RemoveEmptyEntries)[0]

Write-Host "Usuario activo detectado: [$user]"

# 2) Definir rutas
$RemotePathPS = "\\$PC\C$\Users\Public\Documents\snap.ps1"
$RemoteImagePath = "\\$PC\C$\Users\Public\Pictures\screen.png"

# Código de la captura de pantalla
$CodePS = @"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
`$Screen = [System.Windows.Forms.Screen]::PrimaryScreen
`$Bitmap = New-Object System.Drawing.Bitmap(`$Screen.Bounds.Width, `$Screen.Bounds.Height)
`$Graphics = [System.Drawing.Graphics]::FromImage(`$Bitmap)
`$Graphics.CopyFromScreen(0, 0, 0, 0, `$Bitmap.Size)
`$Bitmap.Save('C:\Users\Public\Pictures\screen.png', [System.Drawing.Imaging.ImageFormat]::Png)
`$Graphics.Dispose()
`$Bitmap.Dispose()
"@

# Crear los archivos en el remoto
Write-Host "Preparando archivos remotos..."
$CodePS | Out-File -FilePath $RemotePathPS -Encoding ascii
#Add-Type -TypeDefinition $Source -Language CSharp -OutputAssembly $RemotePathEXE -OutputType ConsoleApplication

# 3) Crear tarea interactiva con PowerShell
$Cmd = "powershell.exe -WindowStyle Hidden -NoLogo -NoProfile -ExecutionPolicy Bypass -File C:\Users\Public\Documents\snap.ps1"
schtasks /create /s $PC /tn "TakeScreenshot" /tr $Cmd /sc once /st 23:59 /ru $user /it /f | Out-Null

# 4) Ejecutar tarea
schtasks /run /s $PC /tn "TakeScreenshot" | Out-Null
foreach ($i in 1..10) {
    $puntos = "." * ($i % 4)
    Write-Host "`rEjecutando captura$puntos   " -NoNewline
    Start-Sleep -Milliseconds 500
}

# 5) Validación real
Write-Host ""
if (Test-Path $RemoteImagePath) {
    Write-Host "[OK] Captura guardada con éxito en: $RemoteImagePath" -ForegroundColor Green
} else {
    Write-Host "[ERROR] No se pudo generar la captura. Revisa si la sesión está bloqueada." -ForegroundColor Red
}

# Eliminar la tarea y ejecutables
Write-Host "Limpiando rastros..."
schtasks /delete /s $PC /tn "TakeScreenshot" /f | Out-Null
Remove-Item -Path $RemotePathPS -Force -ErrorAction SilentlyContinue