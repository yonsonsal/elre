<#
Hito B - instalar el plugin OIDC/OAuth2 community de GeoServer (sec-oidc)

A diferencia de 01-Install-ADDSForest.ps1 y 02-Install-ADFS.ps1 (que instalan el propio AD FS -
SOLO para este laboratorio; en el cliente real el AD FS ya existe y lo administra su equipo de
IT), este script SI es 100% reproducible en la maquina real del cliente: instala el plugin
community `sec-oidc` sobre un GeoServer ya desplegado, detectando y resolviendo automaticamente
conflictos de version con dependencias que el core de GeoServer ya trae (tipico con Jackson,
Spring, etc. en modulos community).

Requiere: GeoServer ya desplegado, Tomcat DETENIDO (no instalar con el servicio corriendo).

Idempotente: correrlo de nuevo con el mismo zip no debería duplicar ni romper nada (compara por
nombre-base sin version, se queda siempre con la version mas nueva).
#>

param(
    [string]$PluginZipUrl = "https://build.geoserver.org/geoserver/2.28.x/community-latest/geoserver-2.28-SNAPSHOT-sec-oidc-plugin.zip",
    [string]$GeoServerLibPath = "C:\tomcat9\webapps\geoserver\WEB-INF\lib",
    [string]$WorkDir = "C:\deploy\sec-oidc-install"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$zipPath = Join-Path $WorkDir "sec-oidc-plugin.zip"
$extractPath = Join-Path $WorkDir "extracted"

Write-Host "Descargando plugin desde $PluginZipUrl..." -ForegroundColor Cyan
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Invoke-WebRequest -Uri $PluginZipUrl -OutFile $zipPath

Write-Host "Extrayendo a $extractPath (carpeta aparte, no pisa nada todavia)..." -ForegroundColor Cyan
Expand-Archive -Path $zipPath -DestinationPath $extractPath -Force

function Get-BaseName($fileName) {
    return [System.IO.Path]::GetFileNameWithoutExtension($fileName) -replace '-[\d.]+(-SNAPSHOT)?$', ''
}

function Get-JarVersion($fileName) {
    if ($fileName -match '-([\d]+(?:\.[\d]+){1,3})(-SNAPSHOT)?\.jar$') {
        return [version]($matches[1] -replace '(\.0)+$', '' -replace '^$', '0')
    }
    return $null
}

$nuevos = Get-ChildItem $extractPath
$existentes = Get-ChildItem $GeoServerLibPath

$instalados = @()
$reemplazados = @()
$saltados = @()

foreach ($nuevo in $nuevos) {
    $baseNuevo = Get-BaseName $nuevo.Name
    $conflictos = $existentes | Where-Object { (Get-BaseName $_.Name) -eq $baseNuevo -and $_.Name -ne $nuevo.Name }

    if ($conflictos) {
        foreach ($viejo in $conflictos) {
            $vViejo = Get-JarVersion $viejo.Name
            $vNuevo = Get-JarVersion $nuevo.Name

            if ($vViejo -and $vNuevo -and $vViejo -gt $vNuevo) {
                Write-Host "ATENCION: $($viejo.Name) (existente, mas nueva) vs $($nuevo.Name) (plugin, mas vieja) - se mantiene la existente, no se instala la del plugin" -ForegroundColor Red
                $saltados += $nuevo.Name
                continue
            }

            Write-Host "Conflicto de version: $($viejo.Name) -> $($nuevo.Name) (se instala la mas nueva)" -ForegroundColor Yellow
            Remove-Item (Join-Path $GeoServerLibPath $viejo.Name) -Force
            $reemplazados += "$($viejo.Name) -> $($nuevo.Name)"
        }
    }

    if ($saltados -notcontains $nuevo.Name) {
        Copy-Item $nuevo.FullName -Destination $GeoServerLibPath -Force
        $instalados += $nuevo.Name
    }
}

Write-Host "`n=== Resumen ===" -ForegroundColor Green
Write-Host "Jars instalados/actualizados: $($instalados.Count)"
if ($reemplazados.Count -gt 0) {
    Write-Host "Conflictos de version resueltos (se saco la version vieja del core/otro plugin):"
    $reemplazados | ForEach-Object { Write-Host "  - $_" }
}
if ($saltados.Count -gt 0) {
    Write-Host "Jars del plugin NO instalados por ser mas viejos que lo ya presente (revisar a mano):" -ForegroundColor Red
    $saltados | ForEach-Object { Write-Host "  - $_" }
}

Write-Host "`nSiguiente paso: 06-Import-IdP-Certificate.ps1 (solo si el certificado del IdP no es de una CA publica ya confiada por Java), despues configurar el filtro OIDC en GeoServer (Security -> Authentication)." -ForegroundColor Cyan
