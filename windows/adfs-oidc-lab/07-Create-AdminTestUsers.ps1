<#
Fase 0 - Prototipo AD FS real
Fase C (Role Service JDBC): usuarios de prueba para los 2 roles de administracion, que no
estaban contemplados en 04-Create-TestUsers.ps1 (ese script solo cubre lectura/escritura/sin-rol).
Ver plan-prototipo-validacion-oidc.md:
  - usuario4 -> se le va a asignar el rol demo_a en GeoServer (admin SOLO del workspace demo,
    via regla de Data Security demo.*.a - NO es admin global de GeoServer)
  - usuario5 -> se le va a asignar el rol ADMIN en GeoServer (admin GLOBAL, mapeado al rol de
    sistema ROLE_ADMINISTRATOR via el campo "adminRoleName" del Role Service JDBC)

Correr despues de 04-Create-TestUsers.ps1, misma VM, PowerShell elevado.
Idempotente: si el usuario ya existe, lo salta en vez de fallar.
#>

$ErrorActionPreference = "Stop"

$TestPassword = Read-Host -Prompt "Contrasena para usuario4 y usuario5 (se pedira oculta)" -AsSecureString

$usuarios = @(
    @{ Sam = "usuario4"; Given = "Dario"; Surname = "AdminWorkspace" }
    @{ Sam = "usuario5"; Given = "Eva";   Surname = "AdminGlobal"    }
)

foreach ($u in $usuarios) {
    $existente = Get-ADUser -Filter "SamAccountName -eq '$($u.Sam)'" -ErrorAction SilentlyContinue
    if ($existente) {
        Write-Host "$($u.Sam) ya existe, se omite." -ForegroundColor Yellow
        continue
    }

    Write-Host "Creando $($u.Sam) ($($u.Given) $($u.Surname))..." -ForegroundColor Cyan
    New-ADUser -SamAccountName $u.Sam `
        -Name "$($u.Given) $($u.Surname)" `
        -GivenName $u.Given -Surname $u.Surname `
        -UserPrincipalName "$($u.Sam)@saltogrande-lab.local" `
        -EmailAddress "$($u.Sam)@saltogrande-lab.local" `
        -AccountPassword $TestPassword `
        -Enabled $true -PasswordNeverExpires $true -ChangePasswordAtLogon $false
}

Write-Host "`nListo. usuario4 (admin workspace 'demo') y usuario5 (admin global) disponibles." -ForegroundColor Green
Write-Host "Siguiente paso: alta del Role Service JDBC en GeoServer con el schema roles/role_props/user_roles" -ForegroundColor Cyan
Write-Host "y adminRoleName=ADMIN, segun plan-prototipo-validacion-oidc.md Fase C." -ForegroundColor Cyan
