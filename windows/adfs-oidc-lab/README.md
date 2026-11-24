# Laboratorio AD FS/OIDC — Fase 0 (validación independiente)

Prototipo de laboratorio, **separado de la licitación Salto Grande (PA 14820, ya cerrada/enviada)**,
para validar en la práctica la arquitectura de autenticación propuesta en esa oferta: AD FS como
Identity Provider OIDC + Role Service JDBC de GeoServer (sin User/Group Service, sin LDAP). No es
parte del compromiso contractual — es verificación propia para reducir riesgo antes de una
eventual adjudicación/ejecución real.

Corre sobre la misma VM del [despliegue nativo de Windows Server](../README.md)
(`plugineta-windows-test`, GCP), promovida a Controlador de Dominio de un bosque nuevo
(`saltogrande-lab.local`, NetBIOS `SGLAB`) — track separado de ese runbook, que dejó la
autenticación fuera de alcance.

## Qué prueba

1. **Fase A — AD FS de laboratorio** (✅ completa): instalar y configurar un AD FS real (no un
   simulador), registrar GeoServer como cliente OIDC confidencial, y crear usuarios de prueba.
2. **Hito B — plugin OIDC/OAuth2 community de GeoServer** (en curso): integrar GeoServer con ese
   AD FS vía el plugin `sec-oidc`. Es el punto más incierto de todo el prototipo.
3. **Fase C** (pendiente): Role Service JDBC + permisos por jerarquía de roles.
4. **Fase D** (bonus, pendiente): logout federado end-to-end.

## Scripts (Fase A, corridos en este orden vía RDP, PowerShell elevado)

| Script | Qué hace |
|---|---|
| `01-Install-ADDSForest.ps1` | Promueve la VM a Controlador de Dominio de un bosque nuevo (`saltogrande-lab.local`). Reinicia la VM sola al terminar. |
| `02-Install-ADFS.ps1` | Instala el rol AD FS, genera el certificado autofirmado, arma la granja standalone. Idempotente. |
| `03-Register-OIDC-Client.ps1` | Registra GeoServer como cliente OIDC (Application Group + Server Application + Web API), genera Client ID/Secret, los guarda en `C:\deploy\adfs-oidc-client.json`. |
| `04-Create-TestUsers.ps1` | Crea `usuario1`/`usuario2`/`usuario3` en AD. |
| `00-Check-Estado.ps1` | Diagnóstico de estado — se puede correr en cualquier momento para ver qué falta. |

`conceptos-adfs-basico.md` traduce el universo Microsoft (AD DS, AD FS, "roles" de Windows Server)
a términos OIDC/OAuth2 ya conocidos — útil para quien no tiene experiencia previa con AD/AD FS.

Requiere permisos de **Domain Admin** para `Install-AdfsFarm` (script 02) — la cuenta admin
habitual de la VM no alcanza, ver troubleshooting abajo.

## Estado al 2026-11-23

- ✅ Fase A completa y validada de punta a punta: dominio, granja AD FS, certificado, discovery
  endpoint (`https://PLUGINETA-WINDO.saltogrande-lab.local/adfs/.well-known/openid-configuration`),
  cliente OIDC registrado, 3 usuarios de prueba creados y confirmados (`Enabled=True`,
  `PasswordExpired=False`).
- ⏳ Login interactivo de un usuario de prueba contra la página de sign-on de AD FS: todavía no
  probado.
- ⏳ Hito B: GeoServer confirmado en v2.28.0 sin el plugin OIDC instalado. Plugin elegido para
  instalar: `sec-oidc` (reemplazo oficial según
  [GSIP 239](https://github.com/geoserver/geoserver/wiki/GSIP-239), build continuo de la rama
  2.28.x). Todavía no descargado ni instalado.

## Troubleshooting

| Problema | Causa / fix |
|---|---|
| `Install-AdfsFarm` pide "Domain Administrator credentials" | La cuenta admin habitual de la VM **no** es Domain Admin, solo admin local/builtin. Usar `SGLAB\Administrator`: `runas /user:SGLAB\Administrator /noprofile "powershell.exe -ExecutionPolicy Bypass"` desde una sesión ya logueada, sin reconectar por RDP. |
| Discovery endpoint no resuelve (`could not be resolved`) | AD FS calcula el Federation Service Name con el nombre NetBIOS truncado a 15 caracteres (ej. `PLUGINETA-WINDO`), que puede no tener registro DNS si solo existe el hostname completo. Agregar un registro A: `Add-DnsServerResourceRecordA -Name "<nombre-netbios>" -ZoneName "<dominio>" -IPv4Address "<ip-interna>"`. |
| `Invoke-WebRequest` contra el discovery endpoint falla con "unexpected error on a send" aun con el certificado y TLS 1.2 forzados | Quirk del stack TLS viejo de PowerShell 5.1 (.NET Framework), no un problema del servidor. Confirmar vía un browser moderno (Edge) en la misma VM. |
| `param` no reconocido como cmdlet / `Add-AdfsApplicationGroup` no reconocido | Bugs ya corregidos en `03-Register-OIDC-Client.ps1` en este repo: `param()` debe ser la primera instrucción real del script, y el cmdlet correcto es `New-AdfsApplicationGroup` (no `Add-`). |
| `New-ADUser` falla por complejidad de password y deja un usuario "fantasma" | Password no cumplía la política de dominio. Borrar el usuario a medio crear (`Remove-ADUser -Identity "<nombre>" -Confirm:$false`) y re-correr el script con una password válida. |

## Pendiente / bugs menores conocidos (no urgentes)

- `02-Install-ADFS.ps1` usa `$env:COMPUTERNAME` (nombre NetBIOS) para el Federation Service Name
  en vez del hostname DNS completo — funciona gracias al registro DNS agregado a mano, pero es
  frágil si se rearma el farm desde cero.
- `00-Check-Estado.ps1` busca `adfs-oidc-client.json` en `C:\deploy\prototipo-adfs\` en vez de
  `C:\deploy\` (donde el script 03 realmente lo guarda) — reporta falsamente que el script 03 no
  corrió.
