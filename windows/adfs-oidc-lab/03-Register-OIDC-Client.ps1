<#
Fase 0 - Prototipo AD FS real
Paso 3/4: registra GeoServer como cliente OIDC en este AD FS de laboratorio
(Application Group con Server Application + Web API, igual que haria el equipo de IT de
Salto Grande con el AD FS real - ver plan-tecnico-autenticacion-roles.md, punto "Quien
registra el cliente OIDC en AD FS").

Correr despues de 02-Install-ADFS.ps1, en la misma VM, PowerShell elevado.

NOTA: esta es una primera pasada basada en los cmdlets documentados de AD FS. Es esperable
tener que ajustar algo (nombres de claims, politica de acceso) contra la ejecucion real -
mismo criterio que se uso para los scripts de Fase 1 del despliegue nativo.
#>

param(
    [string]$GeoServerBaseUrl = "http://localhost:8080/geoserver"
)

$ErrorActionPreference = "Stop"

$AppGroupName = "GeoServer-Plugineta"
$RedirectUri  = "$GeoServerBaseUrl/web/login/oauth2/code/oidc"
$ClientId     = [guid]::NewGuid().ToString()
$ApiIdentifier = "$GeoServerBaseUrl"

Write-Host "Redirect URI: $RedirectUri" -ForegroundColor Cyan
Write-Host "Client ID (a usar en GeoServer): $ClientId" -ForegroundColor Cyan

Write-Host "Creando Application Group..." -ForegroundColor Cyan
New-AdfsApplicationGroup -Name $AppGroupName -ApplicationGroupIdentifier $AppGroupName

# Reglas basicas de claims: UPN, email, nombre - GeoServer va a leer el claim configurado
# (tipicamente upn o preferred_username) para resolver el username contra el Role Service.
$rules = @'
@RuleTemplate = "LdapClaims"
@RuleName = "Send LDAP Attributes"
c:[Type == "http://schemas.microsoft.com/ws/2008/06/identity/claims/windowsaccountname", Issuer == "AD AUTHORITY"]
 => issue(store = "Active Directory", types = ("http://schemas.xmlsoap.org/ws/2005/05/identity/claims/upn", "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress", "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/givenname"), query = ";userPrincipalName,mail,givenName;{0}", param = c.Value);
'@

Write-Host "Creando Web API Application (audience/resource)..." -ForegroundColor Cyan
Add-AdfsWebApiApplication `
    -Name "GeoServer Web API" `
    -ApplicationGroupIdentifier $AppGroupName `
    -Identifier $ApiIdentifier `
    -AccessControlPolicyName "Permit everyone" `
    -IssuanceTransformRules $rules

Write-Host "Creando Server Application (client confidencial, con secret)..." -ForegroundColor Cyan
$serverApp = Add-AdfsServerApplication `
    -Name "GeoServer Server App" `
    -ApplicationGroupIdentifier $AppGroupName `
    -RedirectUri $RedirectUri `
    -Identifier $ClientId `
    -GenerateClientSecret

$ClientSecret = $serverApp.ClientSecret

# IMPORTANTE - no es un detalle de este laboratorio, pasa igual contra CUALQUIER AD FS:
# un cliente OIDC generico (como el plugin sec-oidc de GeoServer) que solo pide scope=openid,
# sin mandar el parametro 'resource' propio de AD FS (herencia de su arquitectura WS-Federation/
# WS-Trust, no es parte del estandar OIDC), cae por defecto en el recurso interno
# 'identityserver/selfscope' de AD FS - y un Server Application nuevo no tiene permiso sobre ese
# recurso por defecto. Sin este paso, el login falla con MSIS9321/MSIS9368 "forbidden to access
# the resource ... selfscope" (primero por el scope 'openid', despues por cada scope adicional
# que AD FS exige para ese recurso - no vienen documentados, se fueron descubriendo probando: son
# scopes propios de AD FS para flujos nativos de Windows (Hello for Business, certificados de
# dispositivo), irrelevantes para un login web como el nuestro, pero igual hay que otorgarlos.
Write-Host "Otorgando permiso sobre el recurso interno 'selfscope' de AD FS (requerido para cualquier login OIDC generico, no especifico de este laboratorio)..." -ForegroundColor Cyan
Grant-AdfsApplicationPermission `
    -ClientRoleIdentifier $ClientId `
    -ServerRoleIdentifier "http://schemas.microsoft.com/ws/2009/12/identityserver/selfscope" `
    -ScopeNames @("openid", "aza", "profile", "winhello_cert", "logon_cert", "user_impersonation", "email", "allatclaims", "vpn_cert")

Write-Host "`n=== Datos para configurar el modulo OIDC en GeoServer ===" -ForegroundColor Green
Write-Host "Discovery URL : https://$env:COMPUTERNAME.saltogrande-lab.local/adfs/.well-known/openid-configuration"
Write-Host "Client ID     : $ClientId"
Write-Host "Client Secret : $ClientSecret"
Write-Host "Redirect URI  : $RedirectUri"
Write-Host "Scope minimo  : openid"
Write-Host "==========================================================`n" -ForegroundColor Green

# Guardar en un archivo para no perder los datos (el secret no se vuelve a mostrar)
$out = @{
    discovery_url = "https://$env:COMPUTERNAME.saltogrande-lab.local/adfs/.well-known/openid-configuration"
    client_id     = $ClientId
    client_secret = $ClientSecret
    redirect_uri  = $RedirectUri
} | ConvertTo-Json

$out | Out-File -FilePath "C:\deploy\adfs-oidc-client.json" -Encoding utf8
Write-Host "Guardado tambien en C:\deploy\adfs-oidc-client.json" -ForegroundColor Cyan
Write-Host "`nSiguiente paso: 04-Create-TestUsers.ps1" -ForegroundColor Cyan
