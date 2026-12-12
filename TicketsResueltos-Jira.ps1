$jql = @"
project = SIS
AND issuetype in ("Incidencias - Sistemas", "Requerimientos - Sistemas")
AND status = Resuelto
AND resolved >= startOfDay()
AND resolved <= now()
AND cf[11299] = EM72647765
ORDER BY resolved DESC
"@

$body = @{
    jql        = $jql
    startAt    = 0
    maxResults = 1000
    fields = @(
        "summary",
        "customfield_11298",
        "customfield_11300"
    )
} | ConvertTo-Json -Depth 10

$resultado = Invoke-RestMethod `
    -Uri "https://mesadeayuda.domibco.com.pe:8443/rest/api/2/search" `
    -Method Post `
    -ContentType "application/json" `
    -Body $body `
    -WebSession $jiraSession

$mensajes = foreach ($issue in $resultado.issues) {
    $ticket  = $issue.key
    $titulo  = $issue.fields.summary
    $url = "https://mesadeayuda.domibco.com.pe:8443/browse/$ticket"

    $afectado = $issue.fields.customfield_11298
    $solicitante = $issue.fields.customfield_11300
    if ($afectado -and $afectado.emailAddress) {
        $correo = $afectado.emailAddress
    } elseif ($solicitante -and $solicitante.emailAddress) {
        $correo = $solicitante.emailAddress
    } else {
        $correo = $null
    }
        
    Write-Host $correo -ForegroundColor DarkCyan
    Write-Host ""
    Write-Host "════════════════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host ""

    Write-Host @"
Hola @ 👋,

¡Un gusto saludarte! Tu solicitud ha sido resuelta.

Para ayudarnos a mejorar, te invitamos a completar una breve encuesta de satisfacción. Solo te tomará un minuto y tu opinión es muy valiosa para nosotros.

Detalles de la incidencia:
🆔 Ticket: *$ticket*
📝 Caso: *$titulo*

👉 Accede a la encuesta aquí:
🔗 https://forms.office.com/r/5yMRA4rVEf Encuesta de satisfacción: Soporte N2 Micro

¡Gracias por tu tiempo! Que tengas un excelente día. 🚀
"@

    Write-Host ""
    Write-Host "════════════════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host ""
}

#═══════════════════════════════════════════════════════════════════