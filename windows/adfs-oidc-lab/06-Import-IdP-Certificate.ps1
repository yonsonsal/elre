<#
Hito B - importar al truststore de Java el certificado del IdP (AD FS u otro), para que
GeoServer (proceso Java) confie en el al llamar su discovery endpoint por HTTPS.

100% reproducible en el cliente real EXCEPTO el modo -Local (asume que este script corre en el
propio servidor AD FS - solo valido para este laboratorio, donde AD FS y GeoServer viven en la
misma VM). En el cliente real, el certificado lo exporta el equipo de IT que administra su AD FS,
y se usa el modo -CertPath con el archivo que te entreguen.

IMPORTANTE - este paso puede no hacer falta en el cliente real: si el certificado del AD FS real
esta firmado por una CA publica reconocida (o una CA interna que Windows ya distribuyo via GPO a
los servidores del dominio, pero que Java desconoce igual - Java tiene su PROPIO truststore,
separado del de Windows), este import sigue haciendo falta salvo que ya se haya hecho antes en
este mismo GeoServer. Confirmar primero si falla la conexion por "PKIX path building failed" o
similar antes de asumir que hace falta.
#>

param(
    [string]$CertPath,
    [switch]$Local,
    [string]$Alias = "idp-oidc-cert",
    [string]$KeystorePassword = "changeit"
)

$ErrorActionPreference = "Stop"

if ($Local) {
    Write-Host "Modo -Local: exportando el certificado del AD FS de ESTA maquina (solo valido para el laboratorio, donde AD FS vive en la misma VM que GeoServer)..." -ForegroundColor Cyan
    $cert = Get-AdfsCertificate -CertificateType Service-Communications
    $CertPath = "C:\deploy\idp-cert.cer"
    Export-Certificate -Cert (Get-Item "Cert:\LocalMachine\My\$($cert.Thumbprint)") -FilePath $CertPath | Out-Null
    Write-Host "Certificado exportado a $CertPath" -ForegroundColor Cyan
}

if (-not $CertPath -or -not (Test-Path $CertPath)) {
    throw "Falta el certificado del IdP. Pasalo con -CertPath <archivo.cer/.crt>, entregado por el equipo de IT del cliente, o usa -Local si este script corre en el propio servidor AD FS (solo laboratorio)."
}

if (-not $env:JAVA_HOME) {
    throw "JAVA_HOME no esta seteado - hace falta para ubicar el cacerts de Java que usa Tomcat/GeoServer. Confirmalo con 'echo `$env:JAVA_HOME' antes de correr este script."
}

$cacerts = Join-Path $env:JAVA_HOME "lib\security\cacerts"
if (-not (Test-Path $cacerts)) {
    throw "No se encontro cacerts en $cacerts - verificar que JAVA_HOME apunte al JDK correcto (el que usa Tomcat)."
}

Write-Host "Importando $CertPath al truststore $cacerts (alias '$Alias')..." -ForegroundColor Cyan
& keytool -importcert -alias $Alias -keystore $cacerts -storepass $KeystorePassword -file $CertPath -noprompt

Write-Host "`nListo. Verificar con:" -ForegroundColor Green
Write-Host "keytool -list -keystore `"$cacerts`" -storepass $KeystorePassword -alias $Alias"
Write-Host "`nSiguiente paso: levantar Tomcat (Start-Service Tomcat9) y configurar el filtro OIDC en GeoServer (Security -> Authentication) con el discovery URL, Client ID y Client Secret entregados por quien registro el cliente en AD FS." -ForegroundColor Cyan
