<#
Fase 0 - Prototipo AD FS real
Paso 2/4: instala el rol AD FS y arma la granja (farm) standalone con un certificado
autofirmado (es laboratorio, no produccion - no hace falta un cert de CA real).

Correr DESPUES del reinicio de 01-Install-ADDSForest.ps1, logueado como SGLAB\Administrator,
en PowerShell elevado.
#>

$ErrorActionPreference = "Stop"

$FSName = "$env:COMPUTERNAME.saltogrande-lab.local"   # federation service name
Write-Host "Federation Service Name: $FSName" -ForegroundColor Cyan

# --- Idempotente: si la granja AD FS ya existe, no hay nada mas que hacer ---
try {
    Get-AdfsProperties -ErrorAction Stop | Out-Null
    Write-Host "La granja AD FS ya esta configurada en esta maquina - nada que hacer." -ForegroundColor Green
    Write-Host "Discovery: https://$FSName/adfs/.well-known/openid-configuration" -ForegroundColor Green
    Write-Host "Siguiente paso: 03-Register-OIDC-Client.ps1" -ForegroundColor Cyan
    return
} catch { }

Write-Host "Instalando el rol AD FS (si ya estaba, esto no hace nada)..." -ForegroundColor Cyan
Install-WindowsFeature ADFS-Federation -IncludeManagementTools

# --- Certificado: reusar si ya existe uno para este nombre, si no, crearlo ---
$cert = Get-ChildItem Cert:\LocalMachine\My | Where-Object { $_.Subject -eq "CN=$FSName" } | Select-Object -First 1
if ($cert) {
    Write-Host "Ya existe un certificado para $FSName, lo reuso (thumbprint $($cert.Thumbprint))." -ForegroundColor Yellow
} else {
    Write-Host "Generando certificado autofirmado para $FSName ..." -ForegroundColor Cyan
    $cert = New-SelfSignedCertificate `
        -DnsName $FSName `
        -CertStoreLocation "cert:\LocalMachine\My" `
        -KeyExportPolicy Exportable `
        -NotAfter (Get-Date).AddYears(2)
    Write-Host "Thumbprint del certificado: $($cert.Thumbprint)" -ForegroundColor Yellow
}

# --- Cuenta de servicio: reusar si ya existe, si no, crearla ---
$svcPassword = Read-Host -Prompt "Contrasena para la cuenta de servicio svc_adfs (nueva o la que ya pusiste antes, se pedira oculta)" -AsSecureString
$existingSvc = Get-ADUser -Filter "SamAccountName -eq 'svc_adfs'" -ErrorAction SilentlyContinue
if ($existingSvc) {
    Write-Host "La cuenta svc_adfs ya existe, no la vuelvo a crear (asegurate que la contrasena que pusiste es la misma)." -ForegroundColor Yellow
} else {
    Write-Host "Creando cuenta de servicio svc_adfs..." -ForegroundColor Cyan
    New-ADUser -Name "svc_adfs" -SamAccountName "svc_adfs" `
        -AccountPassword $svcPassword -Enabled $true -PasswordNeverExpires $true
}

$svcCred = New-Object System.Management.Automation.PSCredential(
    "SGLAB\svc_adfs", $svcPassword)

Write-Host "Creando la granja AD FS (standalone)..." -ForegroundColor Cyan
Install-AdfsFarm `
    -CertificateThumbprint $cert.Thumbprint `
    -FederationServiceDisplayName "Salto Grande LAB - AD FS" `
    -FederationServiceName $FSName `
    -ServiceAccountCredential $svcCred

Write-Host "`nListo. Discovery endpoint deberia quedar disponible en:" -ForegroundColor Green
Write-Host "https://$FSName/adfs/.well-known/openid-configuration" -ForegroundColor Green
Write-Host "`nProbar desde la propia VM con:" -ForegroundColor Cyan
Write-Host "  Invoke-WebRequest https://${FSName}/adfs/.well-known/openid-configuration -UseBasicParsing" -ForegroundColor Cyan
Write-Host "(puede tardar 1-2 min en levantar el servicio AD FS la primera vez)" -ForegroundColor Cyan
Write-Host "`nSiguiente paso: 03-Register-OIDC-Client.ps1" -ForegroundColor Cyan
