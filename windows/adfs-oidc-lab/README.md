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

## Alcance: qué es solo de este laboratorio vs. qué hay que reproducir en el cliente real

En el cliente real (Salto Grande, o cualquier otro con AD FS propio), **el AD FS ya existe y lo
administra el equipo de IT del cliente** — no es algo que haya que instalar ni configurar de
nuevo. Esto divide los scripts en dos categorías:

| Script | Reproducible en el cliente real |
|---|---|
| `01-Install-ADDSForest.ps1`, `02-Install-ADFS.ps1` | ❌ **No** — solo existen para levantar un AD FS propio en este laboratorio. En el cliente real, AD FS ya está arriba. |
| `04-Create-TestUsers.ps1` | ❌ No — en el cliente real ya hay usuarios reales en su AD, no hace falta crear dummies. |
| `03-Register-OIDC-Client.ps1` | ⚠️ **Zona gris, sin resolver todavía** — requiere permisos de administración sobre el propio AD FS. En el cliente real, probablemente haya que *pedirle* al equipo de IT que registre el cliente (dándoles el redirect URI necesario) y que entreguen discovery URL + Client ID + Secret, en vez de correr este script directamente. A confirmar cuando haya contacto con el AD FS real del cliente. |
| `00-Check-Estado.ps1` | Parcialmente — solo sirve tal cual para diagnosticar este laboratorio (chequea cosas de AD FS que en el cliente real no hace falta chequear), pero la idea de tener un script de diagnóstico sigue aplicando. |
| `05-Install-GeoServer-OIDC-Plugin.ps1` | ✅ **Sí, 100%** — instala el plugin `sec-oidc` en cualquier GeoServer ya desplegado, resolviendo conflictos de versión de jars automáticamente. No depende de nada específico de este laboratorio. |
| `06-Import-IdP-Certificate.ps1` | ✅ Sí, con el modo `-CertPath` (el modo `-Local` que auto-exporta el certificado es solo válido acá, donde AD FS y GeoServer viven en la misma VM). En el cliente real, el certificado lo entrega el equipo de IT que administra su AD FS. |

En criollo: **todo lo de GeoServer (plugin, truststore, configuración del filtro OIDC) es 100%
tuyo y reproducible desde cero. Todo lo de AD FS en sí, dado.** Lo único sin resolver es si
"registrar el cliente OIDC" (que sí requiere tocar AD FS) también te toca a vos con acceso
delegado, o si es un pedido que le hacés al equipo de IT del cliente.

## Scripts (Fase A, corridos en este orden vía RDP, PowerShell elevado)

| Script | Qué hace |
|---|---|
| `01-Install-ADDSForest.ps1` | Promueve la VM a Controlador de Dominio de un bosque nuevo (`saltogrande-lab.local`). Reinicia la VM sola al terminar. |
| `02-Install-ADFS.ps1` | Instala el rol AD FS, genera el certificado autofirmado, arma la granja standalone. Idempotente. |
| `03-Register-OIDC-Client.ps1` | Registra GeoServer como cliente OIDC (Application Group + Server Application + Web API), genera Client ID/Secret, los guarda en `C:\deploy\adfs-oidc-client.json`. |
| `04-Create-TestUsers.ps1` | Crea `usuario1`/`usuario2`/`usuario3` en AD. |
| `00-Check-Estado.ps1` | Diagnóstico de estado — se puede correr en cualquier momento para ver qué falta. |

## Scripts (Hito B, 100% reproducibles contra cualquier AD FS ya existente)

| Script | Qué hace |
|---|---|
| `05-Install-GeoServer-OIDC-Plugin.ps1` | Descarga el plugin `sec-oidc`, lo instala en `WEB-INF/lib`, y resuelve automáticamente conflictos de versión con jars que el core de GeoServer ya trae (ej. Jackson) — se queda siempre con la versión más nueva entre las dos, y avisa si detecta un caso raro donde la del plugin sería un downgrade. Idempotente. |
| `06-Import-IdP-Certificate.ps1` | Importa el certificado del IdP al truststore de Java (`cacerts`) que usa Tomcat/GeoServer — necesario si el certificado no es de una CA pública ya confiada por Java (el truststore de Java es propio, separado del de Windows). Modo `-CertPath <archivo>` para el caso real (certificado entregado por el cliente); modo `-Local` solo válido en este laboratorio. |

`conceptos-adfs-basico.md` traduce el universo Microsoft (AD DS, AD FS, "roles" de Windows Server)
a términos OIDC/OAuth2 ya conocidos — útil para quien no tiene experiencia previa con AD/AD FS.

Requiere permisos de **Domain Admin** para `Install-AdfsFarm` (script 02) — la cuenta admin
habitual de la VM no alcanza, ver troubleshooting abajo.

## Estado al 2026-11-24

- ✅ **Fase A completa al 100%**, incluyendo login interactivo real: los 3 usuarios de prueba
  loguean correctamente en `https://PLUGINETA-WINDO.saltogrande-lab.local/adfs/ls/idpinitiatedsignon.htm`
  (requiere `Set-AdfsProperties -EnableIdpInitiatedSignonPage $true`, deshabilitado por defecto).
- ⏳ Hito B en curso: plugin `sec-oidc` descargado e instalado en `WEB-INF/lib` (25 jars). Se
  encontró y resolvió un conflicto de versión real con Jackson (core traía `2.19.0`,
  el plugin trae `2.21.0` — se mantuvo la más nueva). Ver `05-Install-GeoServer-OIDC-Plugin.ps1`,
  que automatiza esta misma resolución de conflictos. Falta: importar el certificado al truststore
  de Java, levantar Tomcat, y configurar el filtro OIDC en GeoServer.

## Troubleshooting

| Problema | Causa / fix |
|---|---|
| `Install-AdfsFarm` pide "Domain Administrator credentials" | La cuenta admin habitual de la VM **no** es Domain Admin, solo admin local/builtin. Usar `SGLAB\Administrator`: `runas /user:SGLAB\Administrator /noprofile "powershell.exe -ExecutionPolicy Bypass"` desde una sesión ya logueada, sin reconectar por RDP. |
| Discovery endpoint no resuelve (`could not be resolved`) | AD FS calcula el Federation Service Name con el nombre NetBIOS truncado a 15 caracteres (ej. `PLUGINETA-WINDO`), que puede no tener registro DNS si solo existe el hostname completo. Agregar un registro A: `Add-DnsServerResourceRecordA -Name "<nombre-netbios>" -ZoneName "<dominio>" -IPv4Address "<ip-interna>"`. |
| `Invoke-WebRequest` contra el discovery endpoint falla con "unexpected error on a send" aun con el certificado y TLS 1.2 forzados | Quirk del stack TLS viejo de PowerShell 5.1 (.NET Framework), no un problema del servidor. Confirmar vía un browser moderno (Edge) en la misma VM. |
| `param` no reconocido como cmdlet / `Add-AdfsApplicationGroup` no reconocido | Bugs ya corregidos en `03-Register-OIDC-Client.ps1` en este repo: `param()` debe ser la primera instrucción real del script, y el cmdlet correcto es `New-AdfsApplicationGroup` (no `Add-`). |
| `New-ADUser` falla por complejidad de password y deja un usuario "fantasma" | Password no cumplía la política de dominio. Borrar el usuario a medio crear (`Remove-ADUser -Identity "<nombre>" -Confirm:$false`) y re-correr el script con una password válida. |
| Después de instalar un plugin community, Tomcat no arranca o GeoServer tira errores raros de classpath (`NoSuchMethodError`, etc.) | El plugin trae su propia copia de dependencias compartidas con el core (Jackson, Spring, etc.) en una versión distinta — dos jars del mismo nombre-base conviven en `WEB-INF/lib` sin orden de carga garantizado. Usar `05-Install-GeoServer-OIDC-Plugin.ps1`, que detecta esto automáticamente y se queda con la versión más nueva. |
| GeoServer no puede validar el certificado del IdP al llamar su discovery endpoint (`PKIX path building failed` o similar) | El truststore de Java (`cacerts`) es propio y separado del de Windows — un certificado ya confiado por Windows no necesariamente lo está para la JVM. Usar `06-Import-IdP-Certificate.ps1`. |

## Pendiente / bugs menores conocidos (no urgentes)

- `02-Install-ADFS.ps1` usa `$env:COMPUTERNAME` (nombre NetBIOS) para el Federation Service Name
  en vez del hostname DNS completo — funciona gracias al registro DNS agregado a mano, pero es
  frágil si se rearma el farm desde cero.
- `00-Check-Estado.ps1` busca `adfs-oidc-client.json` en `C:\deploy\prototipo-adfs\` en vez de
  `C:\deploy\` (donde el script 03 realmente lo guarda) — reporta falsamente que el script 03 no
  corrió.
