<#
Fase 0 - Prototipo AD FS real
Paso 4/4: crea usuarios dummy en AD, con los mismos nombres que se van a usar despues en el
Role Service JDBC de GeoServer (ver plan-prototipo-validacion-oidc.md, Paso 1 y 3):
  - usuario1 -> se le va a asignar el rol demo.r (lectura) en GeoServer
  - usuario2 -> se le va a asignar el rol demo.w (escritura, hereda demo.r)
  - usuario3 -> SIN rol asignado en GeoServer (para probar el caso "autentica pero sin acceso")

Correr despues de 03-Register-OIDC-Client.ps1, misma VM, PowerShell elevado.
#>

$ErrorActionPreference = "Stop"

$TestPassword = Read-Host -Prompt "Contrasena para los 3 usuarios de prueba (se pedira oculta)" -AsSecureString

$usuarios = @(
    @{ Sam = "usuario1"; Given = "Ana";  Surname = "Lectora"  }
    @{ Sam = "usuario2"; Given = "Beto"; Surname = "Editor"   }
    @{ Sam = "usuario3"; Given = "Cora"; Surname = "SinRol"   }
)

foreach ($u in $usuarios) {
    Write-Host "Creando $($u.Sam) ($($u.Given) $($u.Surname))..." -ForegroundColor Cyan
    New-ADUser -SamAccountName $u.Sam `
        -Name "$($u.Given) $($u.Surname)" `
        -GivenName $u.Given -Surname $u.Surname `
        -UserPrincipalName "$($u.Sam)@saltogrande-lab.local" `
        -EmailAddress "$($u.Sam)@saltogrande-lab.local" `
        -AccountPassword $TestPassword `
        -Enabled $true -PasswordNeverExpires $true -ChangePasswordAtLogon $false
}

Write-Host "`nListo. 3 usuarios creados: usuario1, usuario2, usuario3 (@saltogrande-lab.local)." -ForegroundColor Green
Write-Host "Siguiente paso: configurar el modulo OIDC de GeoServer con los datos de" -ForegroundColor Cyan
Write-Host "C:\deploy\adfs-oidc-client.json, y seguir con el Paso 1/2/3 de plan-prototipo-validacion-oidc.md" -ForegroundColor Cyan
