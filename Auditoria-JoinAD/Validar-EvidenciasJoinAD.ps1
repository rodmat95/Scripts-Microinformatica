<#
    Validar-EvidenciasJoinAD.ps1
    Version: 1.6
    Editor: Stefanini - Rodrigo Ortiz

    Novedades v1.6:
    - Soporte para equipos Ticketera (P[Nro Agencia]TCK[Nro Orden]) y Display (P[Nro Agencia]DPL[Nro Orden]):
        * Validación de OU esperada: domibco.com.pe/MIBANCO/Equipos/PcTicketeras
        * Exentos de validación de evidencias por imágenes en la ruta compartida (Estado Evidencia: 'No Aplica').
        * Contadores propios en el resumen de consola (Ticketeras y Displays).
    - Alineación de reglas de validación de OU con Mover-EquiposAD.ps1:
        * Laptops (L12*): domibco.com.pe/MIBANCO/Equipos/PcOficinaPrincipal/Laptop
        * PCs Oficina Principal (P12*): domibco.com.pe/MIBANCO/Equipos/PcOficinaPrincipal/Win10
        * PCs Agencias (P + 3 dígitos de agencia + cargo registrado):
            - Jefes de Oficina (JBS, JN, GA): .../PcAgencias/JefesOficina
            - Cajeros (RBS, RP): .../PcAgencias/Cajeros
            - Analistas (ADN, ABS, EBS, EDN, EDR, ECP): .../PcAgencias/Analistas
        * Los equipos que no coincidan con ninguna regla registrada ya no se asignan por defecto a Analistas;
          se marcan como 'Sin Regla' e indican "No existe una regla de OU para: <Hostname>".

    Novedades v1.5:
    - Validación de OU en Active Directory según el Hostname del equipo:
        * Laptops: domibco.com.pe/MIBANCO/Equipos/PcOficinaPrincipal/Laptop/<Hostname>
        * PCs Oficina Principal (inician con P12): domibco.com.pe/MIBANCO/Equipos/PcOficinaPrincipal/Win10/<Hostname>
        * PCs Agencias (inician con P y número de agencia, ej: P189, P019, P006):
            - Jefes de Oficina (JBS, JN, GA, ej: P189JBS01, P189JN01, P189GA01): .../PcAgencias/JefesOficina/<Hostname>
            - Cajeros (RBS, RP, ej: P189RBS01, P189RP01): .../PcAgencias/Cajeros/<Hostname>
            - Analistas y otros (ADN, EBS, ABS, EDR y demás): .../PcAgencias/Analistas/<Hostname>
      Se añade columna 'Estado OU' en la consola, resumen de auditoría con detalle de equipos desubicados y campos 'OuActual', 'OuEsperada' y 'OuValida' en la exportación CSV.
    - Filtrado y exclusión de servidores FileServer (prefijo 'FS' seguido de 3 dígitos, ej: FS189, FS019, FS006), omitiéndolos de la búsqueda y del reporte final.
    - Actualización de evidencias: ahora tanto las PC como las Laptop exigen obligatoriamente la evidencia de 'BitLocker'.
    - Optimización en consola: columnas 'Hostname' (mínimo 13 caracteres) y 'Analista' (mínimo 30 caracteres) ampliadas para evitar truncamientos y mejorar la alineación visual.
            
    Novedades v1.4:
    - Actualización del parámetro -FiltrarPorAnalista para buscar por un analista en específico (SamAccountName) mediante Active Directory.
    - Mantiene por defecto el filtro de analistas 'STEFANINI' si no se especifica el parámetro.
    - Soporta '-FiltrarPorAnalista Todos' para consultar sin filtro de analista.

    Novedades v1.3:
    - Identificación automática de marca mediante la Descripción en Active Directory (número de serie).
    - Criterio HP: 10 caracteres con prefijos WS (2UA), PC (1HF, 8CG, 8CC) y LP (5CD, 5CG).
    - Exigencia de 'HPIA' dinámica: obligatoria para equipos HP, omitida para otras marcas (Dell, Lenovo, etc.).
    - Inclusión de 'Marca' en la tabla de consola y 'Marca'/'Serie' en la exportación CSV.

    Requisitos:
    Windows Powershell 5.1
    Active Directory Module for Windows PowerShell
#>

[CmdletBinding()]
param (
    # Ruta base de evidencias para Laptops (equipos con 'L')
    [Parameter()]
    [string]$RutaEvidenciasLp = "\\10.30.20.20\Registro de Atencion - CheckList\+ Laptops",

    # Ruta base de evidencias para PCs (equipos con 'P')
    [Parameter()]
    [string]$RutaEvidenciasPc = "\\10.30.20.20\Registro de Atencion - CheckList\+ PCs",

    # Filtrar por un analista específico (SamAccountName), 'STEFANINI' por defecto, o 'Todos'
    [Parameter()]
    [string]$FiltrarPorAnalista = "STEFANINI",

    # Parámetros opcionales para consultar un rango específico manualmente
    [Parameter()]
    [datetime]$FechaInicioManual,

    [Parameter()]
    [datetime]$FechaFinManual,

    # Ruta de archivo si se desea exportar a CSV
    [Parameter()]
    [string]$ExportarCsv = "C:\TEMP\ReporteJoinAD.csv",

    # Color para resaltar subcarpetas que no inician con 'SIS-' o 'IVANTI-' ('Yellow' o 'Red')
    [Parameter()]
    [ValidateSet('Yellow', 'Red')]
    [string]$ColorNoHomologado = "Yellow"
)

# ==============================================================================
# 1. VERIFICACIÓN DE REQUISITOS Y RESOLUCIÓN DE ANALISTA
# ==============================================================================
if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
    Write-Host "`n[ERROR] El módulo 'ActiveDirectory' para Windows PowerShell no está disponible en este equipo." -ForegroundColor Red
    Write-Host "Instale las herramientas RSAT: Active Directory Domain Services Tools para continuar.`n" -ForegroundColor Yellow
    return
}

if (-not (Get-Module -Name ActiveDirectory)) {
    try {
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            Import-Module ActiveDirectory -UseWindowsPowerShell -ErrorAction Stop
        } else {
            Import-Module ActiveDirectory -ErrorAction Stop
        }
    } catch {
        Write-Host "`n[!] Error al cargar el módulo ActiveDirectory: $($_.Exception.Message)`n" -ForegroundColor Red
        return
    }
}

# Validación y preparación del filtro de analista (búsqueda como en ReporteJoinAD-Usuario.ps1)
$usuarioAnalistaAD = $null
$usuarioDominioEsperado = $null
$esFiltroStefanini = $false
$sinFiltroAnalista = $false
$textoFiltroAnalista = ""

$filtroLimpio = if ($FiltrarPorAnalista) { $FiltrarPorAnalista.Trim() } else { "" }
if ($filtroLimpio.Contains('\')) {
    $filtroLimpio = $filtroLimpio.Split('\')[1]
}

if ([string]::IsNullOrWhiteSpace($filtroLimpio) -or $filtroLimpio -in @('Todos', 'All', '*')) {
    $sinFiltroAnalista = $true
    $textoFiltroAnalista = "Todos (Sin filtro)"
}
elseif ($filtroLimpio -ieq "STEFANINI") {
    $esFiltroStefanini = $true
    $textoFiltroAnalista = "Solo STEFANINI"
}
else {
    # Buscar el usuario específico en AD como en ReporteJoinAD-Usuario.ps1
    try {
        $usuarioAnalistaAD = Get-ADUser -Identity $filtroLimpio -ErrorAction Stop
        $dominioAD = (Get-ADDomain).NetBIOSName
        $usuarioDominioEsperado = "$dominioAD\$($usuarioAnalistaAD.SamAccountName)"
        $textoFiltroAnalista = "$($usuarioAnalistaAD.Name) ($($usuarioAnalistaAD.SamAccountName))"
    }
    catch {
        Write-Error "No se encontró el usuario/analista '$filtroLimpio' en Active Directory. Verifique el nombre de usuario (SamAccountName)."
        return
    }
}

# ==============================================================================
# FUNCIONES AUXILIARES: VALIDACIÓN DE OU POR HOSTNAME
# ==============================================================================
function Convert-DnToCanonicalOu {
    param([string]$DistinguishedName)
    if ([string]::IsNullOrWhiteSpace($DistinguishedName)) { return "" }
    $parts = $DistinguishedName -split '(?<!\\),'
    if ($parts.Count -le 1) { return "" }
    $containerParts = $parts[1..($parts.Count - 1)]
    $ouParts = [System.Collections.Generic.List[string]]::new()
    $dcParts = [System.Collections.Generic.List[string]]::new()
    foreach ($p in $containerParts) {
        if ($p -match '^(?:OU|CN)=(.+)$') { $ouParts.Add($matches[1]) }
        elseif ($p -match '^DC=(.+)$') { $dcParts.Add($matches[1]) }
    }
    $ouParts.Reverse()
    $domain = $dcParts -join '.'
    if ($ouParts.Count -gt 0) {
        return ($domain + '/' + ($ouParts -join '/'))
    }
    return $domain
}

function Get-ExpectedOu {
    param([string]$Hostname)
    if ([string]::IsNullOrWhiteSpace($Hostname)) { return $null }

    $hostUpper = $Hostname.Trim().ToUpper()

    # 1. Laptop (L12*)
    if ($hostUpper -like "L12*") {
        return "domibco.com.pe/MIBANCO/Equipos/PcOficinaPrincipal/Laptop"
    }

    # 2. PCs Agencias con roles registrados: P[Nro Agencia][Cargo][Nro Orden]
    # Jefes de Oficina (JBS, JN, GA)
    if ($hostUpper -match '^P\d{3}(JBS|JN|GA)') {
        return "domibco.com.pe/MIBANCO/Equipos/PcAgencias/JefesOficina"
    }

    # Cajeros (RBS, RP)
    if ($hostUpper -match '^P\d{3}(RBS|RP)') {
        return "domibco.com.pe/MIBANCO/Equipos/PcAgencias/Cajeros"
    }

    # Analistas (ADN, ABS, EBS, EDN, EDR, ECP)
    if ($hostUpper -match '^P\d{3}(ADN|ABS|EBS|EDN|EDR|ECP)') {
        return "domibco.com.pe/MIBANCO/Equipos/PcAgencias/Analistas"
    }

    # Ticketeras y Displays (TCK, DPL)
    if ($hostUpper -match '^P\d{3}(TCK|DPL)') {
        return "domibco.com.pe/MIBANCO/Equipos/PcTicketeras"
    }

    # 3. PCs Oficina Principal (P12*, excluyendo formato de agencia P12[digito][letra])
    if ($hostUpper -match '^P12(?!\d[A-Z])') {
        return "domibco.com.pe/MIBANCO/Equipos/PcOficinaPrincipal/Win10"
    }

    # Si no coincide con ninguna regla registrada
    return $null
}

# ==============================================================================
# 2. CÁLCULO DINÁMICO DE FECHAS Y ENCABEZADO
# ==============================================================================
$hoy = (Get-Date).Date

if ($PSBoundParameters.ContainsKey('FechaInicioManual') -and $PSBoundParameters.ContainsKey('FechaFinManual')) {
    $fechaInicio = $FechaInicioManual
    $fechaFin = $FechaFinManual
    $mensajeRango = "Rango manual: $($fechaInicio.ToString('yyyy-MM-dd')) al $($fechaFin.ToString('yyyy-MM-dd'))"
}
elseif ($hoy.DayOfWeek -eq [System.DayOfWeek]::Monday) {
    # Si es Lunes: toma desde el Viernes 00:00:00 hasta Lunes 00:00:00 (cubre Viernes, Sábado y Domingo completos)
    $fechaInicio = $hoy.AddDays(-3)
    $fechaFin = $hoy
    $mensajeRango = "Lunes detectado: Evaluando desde el Viernes ($($fechaInicio.ToString('yyyy-MM-dd'))) hasta el Domingo"
}
else {
    # Martes a Domingo: toma el día anterior completo
    $fechaInicio = $hoy.AddDays(-1)
    $fechaFin = $hoy
    $mensajeRango = "Evaluando día anterior: $($fechaInicio.ToString('yyyy-MM-dd'))"
}

Write-Host "`n==============================================================================" -ForegroundColor Cyan
Write-Host " VALIDACIÓN DE EVIDENCIAS - EQUIPOS UNIDOS AL DOMINIO" -ForegroundColor Yellow
Write-Host " $mensajeRango" -ForegroundColor Cyan
Write-Host " Filtro analista  : $textoFiltroAnalista" -ForegroundColor Gray
Write-Host " Filtro VMs       : Ignorar Azure y On-premise" -ForegroundColor Gray
Write-Host " Filtro FS        : Ignorar FileServers" -ForegroundColor Gray
Write-Host " Ruta PCs         : $RutaEvidenciasPc" -ForegroundColor Gray
Write-Host " Ruta Laptops     : $RutaEvidenciasLp" -ForegroundColor Gray
Write-Host " Criterio Marca   : HP = incluye HPIA | Dell/Lenovo = sin HPIA" -ForegroundColor Gray
Write-Host " Criterio Img HP  : Laptops y PCs = 10 evidencias (incluye BitLocker y HPIA)" -ForegroundColor Gray
Write-Host " Criterio Img EXT : Laptops y PCs = 9 evidencias (incluye BitLocker)" -ForegroundColor Gray
Write-Host " Criterio Subc    : Nombrada por el SIS o IVANTI" -ForegroundColor Gray
Write-Host " Excepción Img    : Ticketeras y Displays no requieren evidencias" -ForegroundColor Gray
Write-Host " Criterio OU      : Valida OU según reglas de Hostname (L12, P12, Agencias, TCK/DPL)" -ForegroundColor Gray
Write-Host " Criterio Fecha   : Subcarpeta e Imágenes >= Fecha de Subida del Dominio" -ForegroundColor Gray
Write-Host "==============================================================================" -ForegroundColor Cyan

# Validar accesibilidad de las rutas de red
if (-not (Test-Path -LiteralPath $RutaEvidenciasLp -PathType Container -ErrorAction SilentlyContinue)) {
    Write-Warning "AVISO: No se puede acceder a la ruta de Laptops '$RutaEvidenciasLp'."
}
if (-not (Test-Path -LiteralPath $RutaEvidenciasPc -PathType Container -ErrorAction SilentlyContinue)) {
    Write-Warning "AVISO: No se puede acceder a la ruta de PCs '$RutaEvidenciasPc'."
}

# ==============================================================================
# 3. CONSULTA EN ACTIVE DIRECTORY
# ==============================================================================
Write-Host "`nConsultando cuentas de equipos creadas en Active Directory..." -ForegroundColor Cyan

$computers = @(Get-ADComputer -Filter {
        WhenCreated -ge $fechaInicio -and WhenCreated -lt $fechaFin
    } -Properties Name, WhenCreated, DistinguishedName, Description, CanonicalName)

if (-not $computers -or $computers.Count -eq 0) {
    Write-Host "No se encontraron equipos unidos al dominio en el período consultado.`n" -ForegroundColor Yellow
    return
}

$totalEquiposAD = $computers.Count
Write-Host "Se encontraron $totalEquiposAD equipo(s) en AD. Validando evidencias e imágenes..." -ForegroundColor Cyan

# ==============================================================================
# 4. PROCESAMIENTO Y VALIDACIÓN DE EVIDENCIAS
# ==============================================================================
$extensionesImagen = @('.png', '.jpg', '.jpeg', '.bmp', '.gif', '.webp', '.tif', '.tiff')
$resultados = [System.Collections.Generic.List[PSCustomObject]]::new()
$vmsIgnoradas = 0
$fileServersIgnorados = 0

foreach ($computer in $computers) {
    try {
        # Ignorar Máquinas Virtuales (Azure inicia con 'A', On-premise inicia con 'V')
        if ($computer.Name -like "A*" -or $computer.Name -like "V*") {
            $vmsIgnoradas++
            continue
        }

        # Ignorar FileServers (FS seguido de 3 dígitos, ej: FS189, FS019, FS006)
        if ($computer.Name -match '^(?i)FS?\d{3}') {
            $fileServersIgnorados++
            continue
        }

        # Obtener Owner (DOMINIO\usuario) de forma segura
        $owner = $null
        try {
            $owner = (Get-Acl -Path "AD:\$($computer.DistinguishedName)" -ErrorAction Stop).Owner
        }
        catch {
            $owner = $null
        }

        $userSam = if ($owner -and $owner.Contains('\')) { $owner.Split('\')[1] } else { $owner }

        # Obtener datos del analista evitando parámetro nulo en Get-ADUser
        $usuario = if (-not [string]::IsNullOrWhiteSpace($userSam)) {
            if ($usuarioAnalistaAD -and $userSam -ieq $usuarioAnalistaAD.SamAccountName) {
                $usuarioAnalistaAD
            }
            else {
                Get-ADUser -Identity $userSam -ErrorAction SilentlyContinue
            }
        }
        else {
            $null
        }
        $nombreAnalista = if ($usuario) { $usuario.Name } else { if ($userSam) { "Desconocido ($userSam)" } else { "Desconocido" } }

        # Aplicar filtro de analista
        $cumpleFiltro = $false
        if ($sinFiltroAnalista) {
            $cumpleFiltro = $true
        }
        elseif ($esFiltroStefanini) {
            $cumpleFiltro = ($usuario -and ($usuario.Name -like "STEFANINI*"))
        }
        elseif ($usuarioAnalistaAD) {
            # Coincidencia con usuario específico (por Owner DOMINIO\usuario o SamAccountName)
            if (($owner -and $owner -ieq $usuarioDominioEsperado) -or ($userSam -and $userSam -ieq $usuarioAnalistaAD.SamAccountName)) {
                $cumpleFiltro = $true
            }
        }

        if ($cumpleFiltro) {
            # Verificar si el equipo sigue activo en AD
            $exists = Get-ADComputer -Identity $computer.DistinguishedName -ErrorAction SilentlyContinue
            $existeEnAD = if ($exists) { "Sí" } else { "No" }

            # Obtener número de serie desde la Descripción en AD
            $serieEquipo = if ($computer.Description) {
                if ($computer.Description -is [array]) {
                    ($computer.Description[0] -as [string]).Trim()
                }
                else {
                    $computer.Description.ToString().Trim()
                }
            }
            else {
                ""
            }

            # Validar si es equipo HP:
            # - Longitud de 10 caracteres / dígitos
            # - Prefijos reconocidos:
            #   * WS (Workstation) : 2UA
            #   * PC (Desktop)     : 1HF, 8CG, 8CC
            #   * LP (Laptop)      : 5CD, 5CG
            $esHP = $false
            if ($serieEquipo.Length -eq 10 -and ($serieEquipo -match '^(?i)(2UA|1HF|8CG|8CC|5CD|5CG)')) {
                $esHP = $true
            }
            $marcaEquipo = if ($esHP) { "HP" } else { "Otra" }

            # Identificar tipo de equipo y lista exacta de nombres requeridos
            $tipoEquipo = "Otro"
            $esTicketeraODisplay = $false
            $rutaBaseSeleccionada = $null
            $nombresRequeridos = @()

            if ($computer.Name -match '^(?i)P\d{3}TCK') {
                $tipoEquipo = "Ticketera"
                $esTicketeraODisplay = $true
            }
            elseif ($computer.Name -match '^(?i)P\d{3}DPL') {
                $tipoEquipo = "Display"
                $esTicketeraODisplay = $true
            }
            elseif ($computer.Name -like "L*") {
                $tipoEquipo = "Laptop"
                $rutaBaseSeleccionada = $RutaEvidenciasLp
                # Base Laptop (9 evidencias comunes): AD, AZURE, Bitlocker, DxDiag, INTUNE, Programas_1, Programas_2, Scan_PS, SCCM
                $nombresRequeridos = @('AD', 'AZURE', 'Bitlocker', 'DxDiag', 'INTUNE', 'Programas_1', 'Programas_2', 'Scan_PS', 'SCCM')
            }
            elseif ($computer.Name -like "P*") {
                $tipoEquipo = "PC"
                $rutaBaseSeleccionada = $RutaEvidenciasPc
                # Base PC (9 evidencias comunes, incluye BitLocker desde v1.5): AD, AZURE, Bitlocker, DxDiag, INTUNE, Programas_1, Programas_2, Scan_PS, SCCM
                $nombresRequeridos = @('AD', 'AZURE', 'Bitlocker', 'DxDiag', 'INTUNE', 'Programas_1', 'Programas_2', 'Scan_PS', 'SCCM')
            }

            # Si es de marca HP, se exige obligatoriamente la evidencia 'HPIA'
            if ($esHP -and $nombresRequeridos.Count -gt 0) {
                $nombresRequeridos += 'HPIA'
                $nombresRequeridos = @($nombresRequeridos | Sort-Object)
            }

            $imagenesEsperadas = $nombresRequeridos.Count

            $tieneCarpetaPadre = "No"
            $tieneEvidenciaValida = $false
            $subcarpetaHomologada = $false
            $cumpleImagenes = $false
            $totalImagenes = 0
            $imagenesFaltantes = ""
            $ultimaSubcarpeta = "[Sin carpeta de equipo]"
            $fechaUltimaSubcarpeta = $null
            $fechaFotoMasAntigua = $null
            $fechaFotoMasReciente = $null
            $estadoEvidencia = "Falta Carpeta"
            $rutaCompletaEvidencia = "N/A"

            if ($esTicketeraODisplay) {
                $tieneCarpetaPadre = "N/A"
                $ultimaSubcarpeta = "[No requiere evidencias]"
                $estadoEvidencia = "No Aplica"
                $rutaCompletaEvidencia = "N/A"
            }
            elseif (-not $rutaBaseSeleccionada) {
                $ultimaSubcarpeta = "[No inicia con L o P]"
                $estadoEvidencia = "Prefijo no reconocido"
            }
            else {
                # Ruta padre esperada: coincide exactamente con el Hostname
                $rutaEquipo = Join-Path -Path $rutaBaseSeleccionada -ChildPath $computer.Name
                $rutaCompletaEvidencia = $rutaEquipo

                if (Test-Path -LiteralPath $rutaEquipo -PathType Container) {
                    $tieneCarpetaPadre = "Sí"
                    $carpetaEquipoItem = Get-Item -LiteralPath $rutaEquipo -ErrorAction SilentlyContinue

                    # Obtener las subcarpetas hijas ordenadas por fecha de última modificación (LastWriteTime)
                    $subcarpetas = Get-ChildItem -LiteralPath $rutaEquipo -Directory -ErrorAction SilentlyContinue |
                    Sort-Object -Property LastWriteTime -Descending

                    if ($subcarpetas -and $subcarpetas.Count -gt 0) {
                        # Tomar la subcarpeta más reciente según su fecha de modificación (LastWriteTime)
                        $masReciente = $subcarpetas[0]
                        $ultimaSubcarpeta = $masReciente.Name
                        # Fecha de modificación de la carpeta (LastWriteTime en vez de CreationTime)
                        $fechaUltimaSubcarpeta = $masReciente.LastWriteTime
                        $rutaCompletaEvidencia = $masReciente.FullName

                        # Validar si el nombre de la subcarpeta inicia con 'SIS-' o 'IVANTI-'
                        $subcarpetaHomologada = ($ultimaSubcarpeta -like "SIS-*" -or $ultimaSubcarpeta -like "IVANTI-*")

                        # Obtener todos los archivos de imagen en la subcarpeta
                        $archivosImagen = @(Get-ChildItem -LiteralPath $masReciente.FullName -File -Recurse -ErrorAction SilentlyContinue |
                            Where-Object { $_.Extension -and ($extensionesImagen -contains $_.Extension.ToLower()) })

                        # Extraer nombres sin extensión (BaseName), insensible a mayúsculas
                        $nombresEncontrados = @($archivosImagen | Where-Object { -not [string]::IsNullOrWhiteSpace($_.BaseName) } | ForEach-Object { $_.BaseName.Trim() })

                        # Validar coincidencias con los nombres requeridos
                        $coincidencias = @($nombresRequeridos | Where-Object { $nombresEncontrados -contains $_ })
                        $faltantes = @($nombresRequeridos | Where-Object { $nombresEncontrados -notcontains $_ })

                        $totalImagenes = $coincidencias.Count
                        $cumpleImagenes = ($totalImagenes -ge $imagenesEsperadas -and $imagenesEsperadas -gt 0)
                        $imagenesFaltantes = if ($faltantes.Count -gt 0) { $faltantes -join ', ' } else { "" }

                        # Obtener fechas de los archivos de imagen (mínima y máxima de modificación)
                        if ($archivosImagen.Count -gt 0) {
                            $medicionFechas = $archivosImagen | Measure-Object -Property LastWriteTime -Minimum -Maximum
                            $fechaFotoMasAntigua = $medicionFechas.Minimum
                            $fechaFotoMasReciente = $medicionFechas.Maximum
                        }

                        # VALIDACIONES:
                        # 1. Validación de Fechas (Subcarpeta e Imágenes):
                        # - La subcarpeta debe haberse modificado en la fecha de Join AD o posterior.
                        # - La imagen más antigua debe haberse modificado en la fecha de Join AD o posterior (evita capturas recicladas/antiguas).
                        $fechaCarpetaValida = if ($fechaUltimaSubcarpeta -and $computer.WhenCreated) {
                            ($fechaUltimaSubcarpeta.Date -ge $computer.WhenCreated.Date)
                        }
                        else {
                            $false
                        }

                        $fechaFotosValida = if ($fechaFotoMasAntigua -and $computer.WhenCreated) {
                            ($fechaFotoMasAntigua.Date -ge $computer.WhenCreated.Date)
                        }
                        else {
                            $false
                        }

                        # Si hay imágenes pero al menos una es previa al Join AD, o la carpeta es previa, se clasifica como Evidencia Antigua
                        $esEvidenciaAntigua = ($totalImagenes -gt 0 -and (-not $fechaFotosValida -or -not $fechaCarpetaValida))

                        if ($totalImagenes -eq 0) {
                            $estadoEvidencia = "Sin Evidencias"
                            $tieneEvidenciaValida = $false
                        }
                        elseif ($esEvidenciaAntigua) {
                            $estadoEvidencia = "Evidencia Antigua"
                            $tieneEvidenciaValida = $false
                        }
                        elseif (-not $cumpleImagenes) {
                            $estadoEvidencia = "Faltan Imágenes"
                            $tieneEvidenciaValida = $false
                        }
                        else {
                            $estadoEvidencia = "Con Evidencia"
                            $tieneEvidenciaValida = $true
                        }
                    }
                    else {
                        # Si no tiene subcarpetas, capturar la fecha de modificación de la carpeta del equipo (LastWriteTime)
                        $fechaUltimaSubcarpeta = if ($carpetaEquipoItem) { $carpetaEquipoItem.LastWriteTime } else { $null }
                        $ultimaSubcarpeta = "[Carpeta vacía]"
                        $estadoEvidencia = "Carpeta sin subcarpetas"
                        $tieneEvidenciaValida = $false
                    }
                }
            }

            # Validación de la OU en Active Directory
            $ouEsperada = Get-ExpectedOu -Hostname $computer.Name
            $ouActual = $null
            if ($computer.CanonicalName) {
                $idxUltimaBarra = $computer.CanonicalName.LastIndexOf('/')
                if ($idxUltimaBarra -gt 0) {
                    $ouActual = $computer.CanonicalName.Substring(0, $idxUltimaBarra)
                }
            }
            if (-not $ouActual -and $computer.DistinguishedName) {
                $ouActual = Convert-DnToCanonicalOu -DistinguishedName $computer.DistinguishedName
            }

            $ouValida = $false
            $estadoOu = "Desconocida"
            if ($ouEsperada -and $ouActual) {
                $ouRelativa = if ($ouEsperada -match '^[^\/]+\/(.+)$') { $matches[1] } else { $ouEsperada }
                if ($ouActual.Trim() -ieq $ouEsperada.Trim() -or $ouActual.EndsWith($ouRelativa, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $ouValida = $true
                    $estadoOu = "Correcta"
                }
                else {
                    $ouValida = $false
                    $estadoOu = "Incorrecta"
                }
            }
            elseif (-not $ouEsperada) {
                $estadoOu = "Sin Regla"
                $ouEsperada = "No existe una regla de OU para: $($computer.Name)"
            }
            else {
                $estadoOu = "Sin OU"
            }

            $resultados.Add([PSCustomObject]@{
                    Hostname             = $computer.Name
                    Tipo                 = $tipoEquipo
                    Marca                = $marcaEquipo
                    Serie                = $serieEquipo
                    EsHP                 = $esHP
                    FechaJoinAD          = $computer.WhenCreated
                    Analista             = $nombreAnalista
                    OuActual             = $ouActual
                    OuEsperada           = $ouEsperada
                    OuValida             = $ouValida
                    EstadoOu             = $estadoOu
                    ExisteEnAD           = $existeEnAD
                    TieneCarpeta         = $tieneCarpetaPadre
                    CantImagenes         = $totalImagenes
                    ImagenesEsperadas    = $imagenesEsperadas
                    ImagenesFaltantes    = $imagenesFaltantes
                    CumpleImagenes       = $cumpleImagenes
                    TieneEvidenciaValida = $tieneEvidenciaValida
                    SubcarpetaHomologada = $subcarpetaHomologada
                    EstadoEvidencia      = $estadoEvidencia
                    UltimaSubcarpeta     = $ultimaSubcarpeta
                    FechaSubidaEvidencia = $fechaUltimaSubcarpeta
                    FechaFotoMasAntigua  = $fechaFotoMasAntigua
                    FechaFotoMasReciente = $fechaFotoMasReciente
                    RutaEvidencia        = $rutaCompletaEvidencia
                })
        }
    }
    catch {
        Write-Warning "Error procesando el equipo $($computer.Name): $_"
    }
}

# ==============================================================================
# 5. SALIDA Y REPORTE FORMATEADO EN CONSOLA
# ==============================================================================
Write-Host "`n"
if ($resultados.Count -eq 0) {
    if ($usuarioAnalistaAD) {
        Write-Host "No se encontraron equipos unidos por el analista '$($usuarioAnalistaAD.Name)' en el período consultado." -ForegroundColor Yellow
    }
    elseif ($esFiltroStefanini) {
        Write-Host "No hubo equipos que cumplieran el filtro de analista STEFANINI en el período." -ForegroundColor Yellow
    }
    else {
        Write-Host "No se encontraron equipos unidos al dominio en el período consultado." -ForegroundColor Yellow
    }
    return
}

# Ordenar por Analista y Fecha de Subida a AD (Join AD)
$resultadosOrdenados = $resultados | Sort-Object Analista, FechaJoinAD -Descending

# Encabezados con alineación fija limpia
# Anchos calculados: Hostname(13), Tipo(10), Marca(6), FechaJoinAD(17), Analista(30), EstadoOU(11), EstadoEvidencia(18), UltimaSubcarpeta(25), Imagenes(10), FechaSubida(17), RutaEvidencia(Libre)
$formatoCabecera = "{0,-13} {1,-10} {2,-6} {3,-17} {4,-30} {5,-11} {6,-23} {7,-25} {8,-10} {9,-17} {10}"
Write-Host ($formatoCabecera -f "Hostname", "Tipo", "Marca", "Fecha Join AD", "Analista", "Estado OU", "Estado Evidencia", "Última Subcarpeta", "Imágenes", "Fecha Subida", "Ruta Evidencia") -ForegroundColor Cyan
Write-Host ($formatoCabecera -f "--------", "----", "-----", "-------------", "--------", "---------", "----------------", "------------------", "-------", "------------", "--------------") -ForegroundColor DarkCyan

foreach ($item in $resultadosOrdenados) {
    # 1. Hostname, Tipo, Marca, Fecha Join AD, Analista
    $textoFechaJoin = if ($item.FechaJoinAD) { $item.FechaJoinAD.ToString("yyyy-MM-dd HH:mm") } else { "-" }
    Write-Host ("{0,-13} " -f $item.Hostname) -NoNewline
    Write-Host ("{0,-10} " -f $item.Tipo) -NoNewline
    
    # Marca con color (Cyan para HP, DarkYellow para Otra)
    $colorMarca = if ($item.Marca -eq "HP") { "Cyan" } else { "DarkYellow" }
    Write-Host ("{0,-6} " -f $item.Marca) -ForegroundColor $colorMarca -NoNewline
    
    Write-Host ("{0,-17} " -f $textoFechaJoin) -NoNewline
    Write-Host ("{0,-30} " -f $item.Analista) -NoNewline

    # Estado OU con color (Green si Correcta, Yellow si Sin Regla, Red si Incorrecta/Sin OU)
    $colorOu = if ($item.OuValida) { "Green" } elseif ($item.EstadoOu -eq "Sin Regla") { "Yellow" } else { "Red" }
    Write-Host ("{0,-11} " -f $item.EstadoOu) -ForegroundColor $colorOu -NoNewline

    # 2. Estado Evidencia con color
    $colorEstado = switch -Wildcard ($item.EstadoEvidencia) {
        "Con Evidencia" { "Green" }
        "No Aplica" { "DarkCyan" }
        "Faltan Imágenes*" { "Yellow" }
        "Sin Evidencias*" { "Red" }
        "Carpeta*" { "DarkRed" }
        "Evidencia Antigua" { "Red" }
        default { "Red" }
    }
    Write-Host ("{0,-23} " -f $item.EstadoEvidencia) -ForegroundColor $colorEstado -NoNewline

    # 3. Última Subcarpeta (Verde si inicia con 'SIS-' o 'IVANTI-', Amarillo/Rojo si no cumple homologación, DarkGray si No Aplica, DarkRed si no hay/vacía)
    if ($item.EstadoEvidencia -eq "No Aplica") {
        $colorSubcarpeta = "DarkGray"
    }
    elseif ($item.TieneCarpeta -eq "Sí" -and $item.UltimaSubcarpeta -and (-not $item.UltimaSubcarpeta.StartsWith("["))) {
        $colorSubcarpeta = if ($item.SubcarpetaHomologada) { "Green" } else { $ColorNoHomologado }
    }
    else {
        $colorSubcarpeta = "DarkRed"
    }
    Write-Host ("{0,-25} " -f $item.UltimaSubcarpeta) -ForegroundColor $colorSubcarpeta -NoNewline

    # 4. Imágenes (ubicada después de Última Subcarpeta: Verde si completo, Rojo si 0/Esperadas, Amarillo si faltan, DarkGray si No Aplica)
    if ($item.EstadoEvidencia -eq "No Aplica") {
        $textoImg = "N/A"
        $colorImg = "DarkGray"
    }
    elseif ($item.TieneCarpeta -eq "Sí" -and $item.UltimaSubcarpeta -ne "[Carpeta vacía]") {
        $textoImg = "$($item.CantImagenes)/$($item.ImagenesEsperadas)"
        $colorImg = if ($item.CumpleImagenes) {
            "Green"
        }
        elseif ($item.CantImagenes -eq 0) {
            "Red"
        }
        else {
            "Yellow"
        }
    }
    else {
        $textoImg = "-"
        $colorImg = "DarkRed"
    }
    Write-Host ("{0,-10} " -f $textoImg) -ForegroundColor $colorImg -NoNewline

    # 5. Fecha de Subida de Carpeta con color (Rojo si es evidencia antigua/desfasada, Verde si válida, DarkGray si No Aplica)
    if ($item.EstadoEvidencia -eq "No Aplica") {
        $textoFecha = "N/A"
        $colorFecha = "DarkGray"
    }
    elseif ($item.FechaSubidaEvidencia) {
        $textoFecha = $item.FechaSubidaEvidencia.ToString("yyyy-MM-dd HH:mm")
        $colorFecha = if ($item.EstadoEvidencia -eq "Evidencia Antigua") {
            "Red"
        }
        elseif ($item.FechaJoinAD -and $item.FechaSubidaEvidencia.Date -ge $item.FechaJoinAD.Date) {
            "Green"
        }
        else {
            "Red"
        }
    }
    else {
        $textoFecha = "-"
        $colorFecha = "DarkRed"
    }
    Write-Host ("{0,-17} " -f $textoFecha) -ForegroundColor $colorFecha -NoNewline

    # 6. Ruta Completa de Evidencia
    Write-Host ("{0}" -f $item.RutaEvidencia) -ForegroundColor Gray
}

Write-Host "`n==============================================================================" -ForegroundColor DarkCyan
$totalEquipos = $resultados.Count
$laptops = @($resultados | Where-Object { $_.Tipo -eq "Laptop" }).Count
$pcs = @($resultados | Where-Object { $_.Tipo -eq "PC" }).Count
$ticketeras = @($resultados | Where-Object { $_.Tipo -eq "Ticketera" }).Count
$displays = @($resultados | Where-Object { $_.Tipo -eq "Display" }).Count
$totalHP = @($resultados | Where-Object { $_.EsHP }).Count
$totalOtrasMarcas = $totalEquipos - $totalHP

$equiposOuCorrecta = @($resultados | Where-Object { $_.OuValida }).Count
$equiposOuSinRegla = @($resultados | Where-Object { $_.EstadoOu -eq "Sin Regla" }).Count
$equiposOuIncorrecta = @($resultados | Where-Object { -not $_.OuValida -and $_.EstadoOu -ne "Sin Regla" }).Count

$conEvidenciaValida = @($resultados | Where-Object { $_.TieneEvidenciaValida }).Count
$conImagenesFaltantes = @($resultados | Where-Object { $_.EstadoEvidencia -like "Faltan Imágenes*" }).Count
$sinEvidencias = @($resultados | Where-Object { $_.EstadoEvidencia -like "Sin Evidencias*" }).Count
$conEvidenciaVieja = @($resultados | Where-Object { $_.EstadoEvidencia -eq "Evidencia Antigua" }).Count
$sinCarpetaOVacia = @($resultados | Where-Object { $_.TieneCarpeta -eq "No" -or $_.UltimaSubcarpeta -eq "[Carpeta vacía]" }).Count
$evidenciaNoAplica = @($resultados | Where-Object { $_.EstadoEvidencia -eq "No Aplica" }).Count
$subcarpetasNoHomologadas = @($resultados | Where-Object { $_.TieneCarpeta -eq "Sí" -and $_.UltimaSubcarpeta -and (-not $_.UltimaSubcarpeta.StartsWith("[")) -and -not $_.SubcarpetaHomologada }).Count

Write-Host " Total Equipos: $totalEquipos (Laptops: $laptops | PCs: $pcs | Ticketeras: $ticketeras | Displays: $displays)" -ForegroundColor Cyan
Write-Host " Marcas       : HP: $totalHP (exige HPIA) | Otras marcas (Dell/Lenovo/etc): $totalOtrasMarcas (sin HPIA)" -ForegroundColor Cyan
Write-Host " Validación OU: Correctas: $equiposOuCorrecta | Incorrectas: $equiposOuIncorrecta | Sin Regla: $equiposOuSinRegla" -ForegroundColor Cyan
Write-Host "  -> Con Evidencia Completa (Fecha e Imágenes OK) : $conEvidenciaValida" -ForegroundColor Green
Write-Host "  -> Faltan Imágenes (Fecha OK pero incompleta)   : $conImagenesFaltantes" -ForegroundColor Yellow
Write-Host "  -> Sin Evidencias (Subcarpeta con 0 imágenes)   : $sinEvidencias" -ForegroundColor Red
Write-Host "  -> Evidencia Antigua (Desfasada/Reutilizada)    : $conEvidenciaVieja" -ForegroundColor Red
Write-Host "  -> Sin Carpeta / Carpeta Vacía                  : $sinCarpetaOVacia" -ForegroundColor DarkRed
Write-Host "  -> No Aplica Evidencia (Ticketera / Display)    : $evidenciaNoAplica" -ForegroundColor DarkCyan

$colorResumenNoHomologada = if ($subcarpetasNoHomologadas -gt 0) { $ColorNoHomologado } else { "Green" }
Write-Host "  -> Subcarpeta sin prefijo SIS o IVANTI          : $subcarpetasNoHomologadas" -ForegroundColor $colorResumenNoHomologada
if ($vmsIgnoradas -gt 0) {
    Write-Host "  -> VMs Ignoradas (Azure / On-Premise)           : $vmsIgnoradas" -ForegroundColor DarkGray
}
if ($fileServersIgnorados -gt 0) {
    Write-Host "  -> FileServers Ignorados (FS)                   : $fileServersIgnorados" -ForegroundColor DarkGray
}
Write-Host "==============================================================================" -ForegroundColor DarkCyan

if ($equiposOuIncorrecta -gt 0) {
    Write-Host "`n[!] ALERTA - EQUIPOS EN OU INCORRECTA EN AD ($equiposOuIncorrecta):" -ForegroundColor Yellow
    foreach ($inc in ($resultados | Where-Object { -not $_.OuValida -and $_.EstadoOu -ne "Sin Regla" })) {
        Write-Host "  - $($inc.Hostname) ($($inc.Tipo)): " -ForegroundColor Red -NoNewline
        Write-Host "Actual: " -ForegroundColor Gray -NoNewline
        Write-Host "'$($inc.OuActual)'" -ForegroundColor Red -NoNewline
        Write-Host " | Esperada: " -ForegroundColor Gray -NoNewline
        Write-Host "'$($inc.OuEsperada)'" -ForegroundColor Green
    }
    Write-Host "==============================================================================" -ForegroundColor DarkCyan
}

if ($equiposOuSinRegla -gt 0) {
    Write-Host "`n[!] AVISO - EQUIPOS SIN REGLA DE OU DEFINIDA ($equiposOuSinRegla):" -ForegroundColor Yellow
    foreach ($sr in ($resultados | Where-Object { $_.EstadoOu -eq "Sin Regla" })) {
        Write-Host "  - [!] No existe una regla de OU para: $($sr.Hostname)" -ForegroundColor Yellow -NoNewline
        Write-Host " ($($sr.Tipo)) | Actual: " -ForegroundColor Gray -NoNewline
        Write-Host "'$($sr.OuActual)'" -ForegroundColor DarkYellow
    }
    Write-Host "==============================================================================" -ForegroundColor DarkCyan
}

# Exportar a CSV si se solicitó
if ($ExportarCsv) {
    $dirCsv = Split-Path -Path $ExportarCsv -Parent
    if ($dirCsv -and -not (Test-Path -LiteralPath $dirCsv -PathType Container)) {
        New-Item -Path $dirCsv -ItemType Directory -Force | Out-Null
    }

    $resultadosOrdenados | Select-Object Hostname, Tipo, Marca, Serie, FechaJoinAD, Analista, OuActual, OuEsperada, OuValida, EstadoOu, ExisteEnAD, TieneCarpeta, EstadoEvidencia, UltimaSubcarpeta, SubcarpetaHomologada, CantImagenes, ImagenesEsperadas, ImagenesFaltantes, CumpleImagenes, FechaSubidaEvidencia, FechaFotoMasAntigua, FechaFotoMasReciente, RutaEvidencia |
    Export-Csv -Path $ExportarCsv -NoTypeInformation -Encoding UTF8
    Write-Host "Reporte exportado en: $ExportarCsv" -ForegroundColor Green
}
