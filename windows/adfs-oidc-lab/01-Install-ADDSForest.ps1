<#
Fase 0 - Prototipo AD FS real (Opcion B: todo en la misma VM que GeoServer)
Paso 1/4: promueve esta VM a Controlador de Dominio de un bosque nuevo de laboratorio.

ADVERTENCIA: esto es un cambio de fondo del sistema operativo (DNS, roles). Ya se tomo un
snapshot de seguridad del disco antes de correr esto (plugineta-windows-test-pre-adfs-...).
Si algo sale mal, se puede restaurar el disco desde ese snapshot.

Correr en PowerShell elevado (Administrador), en la VM plugineta-windows-test via RDP.
Al final de este script la maquina se REINICIA SOLA para completar la promocion a DC.
#>

$ErrorActionPreference = "Stop"

$DomainName   = "saltogrande-lab.local"
$NetBiosName  = "SGLAB"

Write-Host "Instalando el rol AD DS..." -ForegroundColor Cyan
Install-WindowsFeature -Name AD-Domain-Services -IncludeManagementTools

Write-Host "Promoviendo a Controlador de Dominio de un bosque nuevo: $DomainName ..." -ForegroundColor Cyan
Write-Host "Se va a pedir una contrasena DSRM (Directory Services Restore Mode) - anotala." -ForegroundColor Yellow

Install-ADDSForest `
    -DomainName $DomainName `
    -DomainNetbiosName $NetBiosName `
    -InstallDns:$true `
    -SafeModeAdministratorPassword (Read-Host -Prompt "Contrasena DSRM (se pedira de nuevo, oculta)" -AsSecureString) `
    -Force:$true

# Install-ADDSForest reinicia automaticamente al terminar.
# Despues del reinicio, loguearse como SGLAB\Administrator (misma contrasena que ya tenias)
# y seguir con 02-Install-ADFS.ps1
