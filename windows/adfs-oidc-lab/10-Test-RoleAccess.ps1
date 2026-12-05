<#
Fase 0 - Prototipo AD FS real
Fase C: smoke-test de los 5 casos de Role Service JDBC + Data Security, para no tener que repetir
los logins/curls a mano cada vez que se reinstala el prototipo de 0. Ver
09-Configure-RoleService-DataSecurity.md para la tabla de resultado esperado por usuario.

Que prueba, por usuario:
  usuario1 (demo_r)      -> lee OK, escribe FALLA
  usuario2 (demo_w)      -> lee OK, escribe OK
  usuario3 (sin rol)     -> no ve nada (fail-safe)
  usuario4 (demo_a)      -> admin de Data Security SOLO de los 2 workspaces de prueba
  usuario5 (ADMIN)       -> admin global (ve Security completo)

Modo de login: intenta automatizar el forms-auth de AD FS via Invoke-WebRequest -UseBasicParsing
(parsea el HTML a mano con regex en vez de depender del motor de Internet Explorer, que puede no
estar inicializado en un Windows Server recien instalado). Esto es "best effort": el HTML exacto
del formulario de AD FS puede variar entre versiones de Windows Server. Si falla, usar el modo
manual: loguearse una vez por usuario en el browser (incognito) y pasar la cookie JSESSIONID
resultante con -SessionCookies (ver ejemplo al final de este archivo).

.PARAMETER BaseUrl
    Default http://localhost:8080/geoserver

.PARAMETER AdfsHost
    Hostname del AD FS (ej. PLUGINETA-WINDO.saltogrande-lab.local). Requerido para el modo
    automatico de login.

.PARAMETER TestPassword
    Password compartida de usuario1..usuario5 (la que se eligio en 04-Create-TestUsers.ps1 /
    07-Create-AdminTestUsers.ps1). Se pide oculta si no se pasa.

.PARAMETER SessionCookies
    Hashtable opcional { usuario1 = "JSESSIONID_VALUE"; usuario2 = "..."; ... } para saltear el
    login automatico de un usuario puntual (o de todos) y usar una cookie ya obtenida a mano.

.EXAMPLE
    .\10-Test-RoleAccess.ps1 -AdfsHost "PLUGINETA-WINDO.saltogrande-lab.local"

.EXAMPLE
    # Modo manual, sin automatizar el login de ninguno:
    .\10-Test-RoleAccess.ps1 -SessionCookies @{
        usuario1 = "AAAA1111..."; usuario2 = "BBBB2222..."; usuario3 = "CCCC3333...";
        usuario4 = "DDDD4444..."; usuario5 = "EEEE5555..."
    }
#>

param(
    [string]$BaseUrl = "http://localhost:8080/geoserver",
    [string]$AdfsHost,
    [securestring]$TestPassword,
    [hashtable]$SessionCookies = @{}
)

$ErrorActionPreference = "Stop"
$Realm = "saltogrande-lab.local"

$usuarios = @(
    @{ Name = "usuario1"; Role = "demo_r"; CanRead = $true;  CanWrite = $false }
    @{ Name = "usuario2"; Role = "demo_w"; CanRead = $true;  CanWrite = $true  }
    @{ Name = "usuario3"; Role = "(ninguno)"; CanRead = $false; CanWrite = $false }
    @{ Name = "usuario4"; Role = "demo_a"; CanRead = $true;  CanWrite = $true  }
    @{ Name = "usuario5"; Role = "ADMIN";  CanRead = $true;  CanWrite = $true  }
)

$wfsTransactionXml = @"
<?xml version="1.0" encoding="UTF-8"?>
<wfs:Transaction service="WFS" version="1.1.0"
  xmlns:wfs="http://www.opengis.net/wfs"
  xmlns:ogc="http://www.opengis.net/ogc"
  xmlns:workspace-demo-4326="http://workspace-demo-4326">
  <wfs:Update typeName="workspace-demo-4326:points_of_interest_4326">
    <wfs:Property>
      <wfs:Name>description</wfs:Name>
      <wfs:Value>Test 10-Test-RoleAccess.ps1</wfs:Value>
    </wfs:Property>
    <ogc:Filter>
      <ogc:PropertyIsEqualTo>
        <ogc:PropertyName>name</ogc:PropertyName>
        <ogc:Literal>Represa Salto Grande</ogc:Literal>
      </ogc:PropertyIsEqualTo>
    </ogc:Filter>
  </wfs:Update>
</wfs:Transaction>
"@
$wfsXmlPath = Join-Path $env:TEMP "role-access-test-wfst.xml"
[System.IO.File]::WriteAllText($wfsXmlPath, $wfsTransactionXml)

function Get-FormField {
    param([string]$Html, [string]$FieldName)
    if ($Html -match "name=`"$FieldName`"\s+(?:id=`"[^`"]*`"\s+)?value=`"([^`"]*)`"") {
        return [System.Net.WebUtility]::HtmlDecode($Matches[1])
    }
    return $null
}

function Invoke-AdfsLogin {
    param([string]$Username, [securestring]$Password)

    if (-not $AdfsHost) {
        throw "Falta -AdfsHost para el login automatico (o pasa -SessionCookies para este usuario)."
    }
    $plainPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [System.Runtime.InteropServices.Marshal]::SecureStringToGlobalAllocUnicode($Password)
    )

    $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession

    # 1. Disparar el login OIDC desde GeoServer - redirige a AD FS si no hay sesion.
    $r1 = Invoke-WebRequest -Uri "$BaseUrl/web/login/oauth2/authorization/oidc" `
        -WebSession $session -UseBasicParsing -MaximumRedirection 10

    # 2. El HTML resultante es el formulario de login de AD FS (forms-auth). Extraer campos
    #    ocultos (__VIEWSTATE-like / tokens anti-CSRF si los hay) y mandar usuario/password.
    $loginHtml = $r1.Content
    $formAction = $null
    if ($loginHtml -match 'action="([^"]*)"') { $formAction = [System.Net.WebUtility]::HtmlDecode($Matches[1]) }
    if (-not $formAction) { throw "No se pudo encontrar el <form> de login de AD FS en la respuesta. Usar -SessionCookies para este usuario." }
    if ($formAction -notmatch '^https?://') {
        $formAction = "https://$AdfsHost$formAction"
    }

    $body = @{
        UserName     = "$Username@$Realm"
        Password     = $plainPassword
        AuthMethod   = "FormsAuthentication"
        Kmsi         = "true"
    }
    $authAnti = Get-FormField -Html $loginHtml -FieldName "__RequestVerificationToken"
    if ($authAnti) { $body["__RequestVerificationToken"] = $authAnti }

    $r2 = Invoke-WebRequest -Uri $formAction -Method Post -Body $body `
        -WebSession $session -UseBasicParsing -MaximumRedirection 10

    $cookie = $session.Cookies.GetCookies($BaseUrl) | Where-Object { $_.Name -eq "JSESSIONID" }
    if (-not $cookie) {
        throw "Login automatico no genero cookie JSESSIONID de GeoServer para $Username. Probablemente cambio el HTML del formulario de AD FS en esta version de Windows Server - usar -SessionCookies para este usuario en su lugar."
    }
    return $cookie.Value
}

function Test-Read {
    param([string]$JSessionId)
    try {
        $r = Invoke-WebRequest -Uri "$BaseUrl/workspace-demo-4326/wfs?service=WFS&version=1.1.0&request=GetFeature&typeName=workspace-demo-4326:points_of_interest_4326&maxFeatures=1" `
            -Headers @{ Cookie = "JSESSIONID=$JSessionId" } -UseBasicParsing
        return ($r.Content -match "<gml:featureMember" -or $r.Content -match "points_of_interest_4326")
    } catch { return $false }
}

function Test-Write {
    param([string]$JSessionId)
    try {
        $r = Invoke-WebRequest -Uri "$BaseUrl/workspace-demo-4326/wfs" -Method Post `
            -Headers @{ Cookie = "JSESSIONID=$JSessionId"; "Content-Type" = "text/xml" } `
            -InFile $wfsXmlPath -UseBasicParsing
        return ($r.Content -match "<wfs:totalUpdated>1</wfs:totalUpdated>" -or $r.Content -match "totalUpdated>1<")
    } catch { return $false }
}

function Test-GlobalAdmin {
    param([string]$JSessionId)
    try {
        $r = Invoke-WebRequest -Uri "$BaseUrl/rest/security/usergroup/users.json" `
            -Headers @{ Cookie = "JSESSIONID=$JSessionId" } -UseBasicParsing
        return ($r.StatusCode -eq 200)
    } catch { return $false }
}

Write-Host "`n=== Fase C - Smoke test de Role Service JDBC + Data Security ===`n" -ForegroundColor Cyan

if (-not $TestPassword -and ($SessionCookies.Count -lt $usuarios.Count)) {
    $TestPassword = Read-Host -Prompt "Password de usuario1..usuario5 (para los que no vinieron por -SessionCookies)" -AsSecureString
}

$results = @()
foreach ($u in $usuarios) {
    $name = $u.Name
    Write-Host "-- $name (rol esperado: $($u.Role)) --" -ForegroundColor Yellow

    $jsessionid = $SessionCookies[$name]
    if (-not $jsessionid) {
        try {
            $jsessionid = Invoke-AdfsLogin -Username $name -Password $TestPassword
        } catch {
            Write-Host "  LOGIN FALLO: $($_.Exception.Message)" -ForegroundColor Red
            $results += [pscustomobject]@{ Usuario = $name; Login = "FAIL"; Read = "-"; Write = "-"; GlobalAdmin = "-" }
            continue
        }
    }

    $canRead = Test-Read -JSessionId $jsessionid
    $canWrite = Test-Write -JSessionId $jsessionid
    $isGlobalAdmin = Test-GlobalAdmin -JSessionId $jsessionid

    $readOk  = ($canRead -eq $u.CanRead)
    $writeOk = ($canWrite -eq $u.CanWrite)

    Write-Host "  Login: OK"
    Write-Host "  Read:  $canRead (esperado $($u.CanRead)) -> $(if($readOk){'PASS'}else{'FAIL'})" -ForegroundColor $(if($readOk){'Green'}else{'Red'})
    Write-Host "  Write: $canWrite (esperado $($u.CanWrite)) -> $(if($writeOk){'PASS'}else{'FAIL'})" -ForegroundColor $(if($writeOk){'Green'}else{'Red'})
    if ($name -eq "usuario5") {
        Write-Host "  Global admin (REST Security): $isGlobalAdmin -> $(if($isGlobalAdmin){'PASS'}else{'FAIL'})" -ForegroundColor $(if($isGlobalAdmin){'Green'}else{'Red'})
    } elseif ($name -eq "usuario4") {
        Write-Host "  Global admin (REST Security, debe ser FALSE): $isGlobalAdmin -> $(if(-not $isGlobalAdmin){'PASS'}else{'FAIL'})" -ForegroundColor $(if(-not $isGlobalAdmin){'Green'}else{'Red'})
    }

    $results += [pscustomobject]@{
        Usuario = $name; Login = "OK"
        Read = "$canRead/$($u.CanRead)"; Write = "$canWrite/$($u.CanWrite)"
        GlobalAdmin = "$isGlobalAdmin"
    }
}

Write-Host "`n=== Resumen ===" -ForegroundColor Cyan
$results | Format-Table -AutoSize
