# --- CONFIGURACIÓN DE ENTRADA ---
Clear-Host
$remote = Read-Host "Ingrese el nombre o IP del equipo remoto" 
$msg    = (Read-Host "Ingrese el mensaje a mostrar") -replace "'", "''"

# --- LÓGICA DE MODO DE MENSAJE ---
$prank = Read-Host "¿Es un mensaje de broma? (S/N)"

if ($prank -eq "S" -or $prank -eq "s"){
    # --- VALORES A FALSEAR ---
    $fecha     = Get-Date -Format "dd/MM/yyyy"
    $hora      = (Get-Date -Format "hh:mm tt").ToLower()
    $matricula = (Read-Host "Ingrese la matricula del usuario").ToLower()

    # Genera el título con el formato exacto de msg.exe
    $title = ("Mensaje desde $matricula $fecha $hora") -replace "'", "''"
} else {
    $title = (Read-Host "Ingrese el título de la ventana") -replace "'", "''"
}

try {
    Write-Host "`nConectando a $remote" -ForegroundColor Cyan

    # 1. Identificar al usuario activo (sesión interactiva)
    $raw = query user /server:$remote | Select-String "Activo|Active"
    if (-not $raw) { throw "No se encontró sesión activa en $remote." }
    $user = ($raw.ToString() -replace "\s{2,}", "|").Split("|")[0].Trim()

    # 2) Preparar el script inline del MessageBox y codificar en Base64 (UTF-16LE)
    $inline = @"
Add-Type -AssemblyName 'System.Windows.Forms'
[System.Windows.Forms.MessageBox]::Show('$msg', '$title')
"@

    $bytes = [System.Text.Encoding]::Unicode.GetBytes($inline)
    $b64   = [Convert]::ToBase64String($bytes)

    # 3) Construir el XML de la tarea
    $start    = (Get-Date).AddMinutes(2)  # Debe ser futuro
    $startStr = $start.ToString("yyyy-MM-dd'T'HH:mm:ss")

    $xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Author>$env:USERNAME</Author>
    <Description>Mostrar MessageBox con título en sesión interactiva</Description>
  </RegistrationInfo>
  <Triggers>
    <TimeTrigger>
      <StartBoundary>$startStr</StartBoundary>
      <Enabled>true</Enabled>
    </TimeTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$user</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>true</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT5M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe</Command>
      <Arguments>-NoProfile -NoLogo -WindowStyle Hidden -STA -EncodedCommand $b64</Arguments>
    </Exec>
  </Actions>
</Task>
"@

    # 4) Guardar XML temporal y registrar la tarea en el remoto con /xml
    $xmlPath = Join-Path $env:TEMP ("AlertaMsg-{0}.xml" -f ([guid]::NewGuid().ToString('N')))
    Set-Content -Path $xmlPath -Value $xml -Encoding Unicode

    Write-Host "Enviando mensaje a $user" -ForegroundColor Cyan

    # Crear schtasks por XML
    schtasks /create /s $remote /tn AlertaMsg /xml "$xmlPath" /f

    # 5) Ejecutar y limpiar el schtasks
    schtasks /run   /s $remote /tn AlertaMsg | Out-Null
    Start-Sleep -Seconds 3
    schtasks /delete /s $remote /tn AlertaMsg /f | Out-Null

    # Borrar el XML local
    try { Remove-Item $xmlPath -Force -ErrorAction Stop } catch {}

    Write-Host "¡Mensaje enviado con éxito a la pantalla de $user!" -ForegroundColor Green
}
catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
}