<#
.SYNOPSIS
    Prende/apaga/reinicia el servicio nativo de GeoServer (Tomcat9) en la VM Windows, y
    muestra su estado - para no tener que acordarse de los comandos de Get/Start/Stop-Service
    a mano cada vez.

.PARAMETER Action
    Start | Stop | Restart | Status

.EXAMPLE
    .\Manage-GeoServer.ps1 Start
    .\Manage-GeoServer.ps1 Status
#>

param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Start', 'Stop', 'Restart', 'Status')]
    [string]$Action
)

$ErrorActionPreference = "Stop"
$ServiceName = "Tomcat9"

function Show-Status {
    $svc = Get-Service -Name $ServiceName
    $svc | Format-Table Name, Status, StartType -AutoSize
    if ($svc.Status -eq 'Running') {
        Write-Host "GeoServer deberia estar disponible en http://localhost:8080/geoserver/web/" -ForegroundColor Green
    }
}

switch ($Action) {
    'Start' {
        Write-Host "Arrancando $ServiceName..." -ForegroundColor Cyan
        Start-Service -Name $ServiceName
        Start-Sleep -Seconds 10
        Show-Status
    }
    'Stop' {
        Write-Host "Deteniendo $ServiceName..." -ForegroundColor Cyan
        Stop-Service -Name $ServiceName
        Start-Sleep -Seconds 3
        Show-Status
    }
    'Restart' {
        Write-Host "Reiniciando $ServiceName..." -ForegroundColor Cyan
        Restart-Service -Name $ServiceName
        Start-Sleep -Seconds 10
        Show-Status
    }
    'Status' {
        Show-Status
    }
}
