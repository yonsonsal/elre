<#
Diagnostico rapido para saber donde quedo todo al retomar despues de una sesion cortada.
Correr primero, antes de decidir si re-correr algun script. No modifica nada, solo informa.
#>

Write-Host "=== Dominio ===" -ForegroundColor Cyan
try { Get-ADDomain | Select-Object DNSRoot, NetBIOSName, PDCEmulator } catch { Write-Host "No hay dominio (o no se puede consultar)." -ForegroundColor Red }

Write-Host "`n=== Rol AD FS ===" -ForegroundColor Cyan
Get-WindowsFeature ADFS-Federation | Select-Object DisplayName, InstallState

Write-Host "`n=== Certificado AD FS ===" -ForegroundColor Cyan
Get-ChildItem Cert:\LocalMachine\My | Where-Object { $_.Subject -like "*saltogrande-lab*" } |
    Select-Object Subject, Thumbprint, NotAfter

Write-Host "`n=== Cuenta de servicio svc_adfs ===" -ForegroundColor Cyan
try { Get-ADUser -Filter "SamAccountName -eq 'svc_adfs'" | Select-Object Name, Enabled } catch { Write-Host "No existe todavia." -ForegroundColor Yellow }

Write-Host "`n=== Granja AD FS (farm) ===" -ForegroundColor Cyan
try {
    Get-AdfsProperties -ErrorAction Stop | Select-Object Identifier
    Write-Host "La granja ya esta configurada." -ForegroundColor Green
} catch {
    Write-Host "La granja NO esta configurada todavia." -ForegroundColor Yellow
}

Write-Host "`n=== Servicio adfssrv ===" -ForegroundColor Cyan
Get-Service adfssrv -ErrorAction SilentlyContinue | Select-Object Name, Status, StartType

Write-Host "`n=== Usuarios de prueba (script 04) ===" -ForegroundColor Cyan
foreach ($u in "usuario1", "usuario2", "usuario3") {
    $exists = Get-ADUser -Filter "SamAccountName -eq '$u'" -ErrorAction SilentlyContinue
    Write-Host "$u : $(if ($exists) { 'ya existe' } else { 'no existe' })"
}

Write-Host "`n=== Cliente OIDC registrado (script 03) ===" -ForegroundColor Cyan
if (Test-Path "C:\deploy\prototipo-adfs\adfs-oidc-client.json") {
    Write-Host "Ya existe C:\deploy\prototipo-adfs\adfs-oidc-client.json:" -ForegroundColor Green
    Get-Content "C:\deploy\prototipo-adfs\adfs-oidc-client.json"
} else {
    Write-Host "Todavia no se corrio el script 03." -ForegroundColor Yellow
}
