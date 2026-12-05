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
2. **Hito B — plugin OIDC/OAuth2 community de GeoServer** (✅ completa): integrar GeoServer con ese
   AD FS vía el plugin `sec-oidc`. Era el punto más incierto de todo el prototipo.
3. **Fase C — Role Service JDBC + permisos por jerarquía de roles** (✅ completa al 2026-12-05):
   ver sección propia más abajo.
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

## Scripts (Fase C, 100% reproducibles — no dependen de nada específico de este laboratorio)

| Script | Qué hace |
|---|---|
| `07-Create-AdminTestUsers.ps1` | Crea `usuario4`/`usuario5` en AD (los 2 roles de administración que `04-Create-TestUsers.ps1` no cubría). Idempotente — salta usuarios que ya existan. |
| `08-Setup-RoleServiceJDBC.sql` | Schema del Role Service JDBC: tablas `roles`/`role_props`/`user_roles`, jerarquía `demo_r ← demo_w ← demo_a` + rol `ADMIN` suelto, asignación a los 5 usuarios de prueba, `GRANT` a `geoserver_user`. Correr como superusuario `postgres` (ver comentario en el propio script sobre por qué). |
| `09-Configure-RoleService-DataSecurity.md` | Pasos manuales en el admin web de GeoServer (alta del Role Service JDBC, asociarlo al filtro `adfs-oidc`, reglas de Data Security) — no son scripteables, son clicks en una UI. Incluye tabla de resultado esperado por usuario y los gotchas encontrados. |
| `10-Test-RoleAccess.ps1` | Smoke-test re-ejecutable: intenta automatizar el login AD FS de los 5 usuarios y corre los chequeos de lectura/escritura/admin esperados, imprimiendo PASS/FAIL. El login automático es best-effort (parsea el HTML del formulario de AD FS); si falla, acepta `-SessionCookies` con cookies obtenidas a mano como fallback. |

`conceptos-adfs-basico.md` traduce el universo Microsoft (AD DS, AD FS, "roles" de Windows Server)
a términos OIDC/OAuth2 ya conocidos — útil para quien no tiene experiencia previa con AD/AD FS.

Requiere permisos de **Domain Admin** para `Install-AdfsFarm` (script 02) — la cuenta admin
habitual de la VM no alcanza, ver troubleshooting abajo.

## Estado al 2026-11-24

- ✅ **Fase A completa al 100%**, incluyendo login interactivo real: los 3 usuarios de prueba
  loguean correctamente en `https://PLUGINETA-WINDO.saltogrande-lab.local/adfs/ls/idpinitiatedsignon.htm`
  (requiere `Set-AdfsProperties -EnableIdpInitiatedSignonPage $true`, deshabilitado por defecto).
- ✅✅✅ **Hito B completo y validado de punta a punta** — el objetivo central del prototipo. Plugin
  `sec-oidc` instalado (conflicto de versión de Jackson resuelto, core `2.19.0` vs plugin `2.21.0`,
  automatizado en `05-Install-GeoServer-OIDC-Plugin.ps1`), certificado de AD FS importado al
  truststore de Java (`06-Import-IdP-Certificate.ps1`), filtro `adfs-oidc` configurado en
  GeoServer (Security → Authentication, Role source = Role service `default` como placeholder) y
  agregado a la Filter Chain `web`. **Login real confirmado**: `usuario1@saltogrande-lab.local` se
  autentica contra AD FS y GeoServer lo reconoce como `"Logged in as usuario1@saltogrande-lab.local"`
  — el claim `upn` se mapea correctamente al username. Logout federado también confirmado
  funcionando sin configuración extra.
- Se encontró y resolvió un bug real de AD FS (no del laboratorio — aplica a cualquier AD FS): un
  cliente OIDC genérico sin el parámetro `resource` propio de AD FS cae al recurso interno
  `selfscope` y necesita permisos explícitos (`Grant-AdfsApplicationPermission`) sobre una lista de
  scopes no documentada. **Ya formalizado en `03-Register-OIDC-Client.ps1`**, no hace falta
  repetirlo a mano.
## Estado al 2026-12-05 — Fase C completa

- ✅ **Fase C completa y validada de punta a punta**: Role Service JDBC (`jdbc_role_service`)
  conectado a `gis_database` (Postgres nativo de la VM), con 4 roles (`demo_r ← demo_w ← demo_a`,
  `ADMIN` suelto) y 5 usuarios de prueba cubriendo los 5 casos: solo lectura (`usuario1`),
  lectura+escritura (`usuario2`), fail-safe sin rol (`usuario3`), admin solo del workspace de
  prueba (`usuario4`), admin global de GeoServer (`usuario5`). Cambio de rol en caliente (sin
  reiniciar GeoServer) confirmado funcionando.
- Hallazgos no previstos en el plan original: `ROLE_ADMINISTRATOR` se mapea vía el campo
  `adminRoleName` del propio Role Service (no es una fila literal en `roles`); el username real
  que resuelve el claim `upn` es el UPN completo (`usuarioN@saltogrande-lab.local`), no el
  `sAMAccountName` corto; Postgres 15+ revoca `CREATE` en `public` a roles no-owner por default.
  Detalle completo en `09-Configure-RoleService-DataSecurity.md`.
- ⚠️ **Gap de alcance detectado contra el pliego** (no bloquea este prototipo, pendiente antes de
  presentación a cliente): la gestión de roles/usuarios de este prototipo es SQL directo — el
  pliego exige que esto se resuelva desde una pantalla propia de la aplicación, sin acceso técnico
  a la base y sin depender de grupos de AD. Ver nota en `plan-prototipo-validacion-oidc.md`.
- Aclaración de alcance: esto es un **"sabor" alternativo** de autenticación para Open Plugineta
  (AD FS/OIDC + JDBC), no reemplaza el LDAP existente — un cliente usa uno u otro según tenga AD FS
  o no.
- ⏳ Pendiente (no es parte de Fase C): checkpoint de auditoría (`Remote user` en Monitoring
  extension bajo este filtro OIDC — ver `auditoria-trazabilidad.md`), Fase D (logout federado).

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
| Al intentar loguear vía OIDC, AD FS tira `MSIS9321`/`MSIS9368`: "Received invalid OAuth request. The client '...' is forbidden to access the resource '...selfscope'" (con distintos scopes: `aza`, `profile`, `winhello_cert`, etc.) | **No es un bug de este laboratorio — pasa con cualquier AD FS.** Un cliente OIDC genérico que no manda el parámetro `resource` (propio de AD FS, no estándar OIDC) cae al recurso interno `identityserver/selfscope`, y el Server Application no tiene permiso ahí por defecto. Ya resuelto de raíz en `03-Register-OIDC-Client.ps1` (agrega automáticamente `Grant-AdfsApplicationPermission` con la lista completa de scopes necesaria tras crear el Server Application). Si aparece igual (ej. porque el client se registró sin este script), copiar la URL completa del browser en el momento del error — ahí se ve el `scope=...` real pedido — y otorgar los que falten con `Set-AdfsApplicationPermission -TargetIdentifier <ObjectIdentifier> -AddScope @(...)`. |
| El filtro OIDC está creado y configurado pero el login no cambia nada / sigue pidiendo usuario y contraseña de GeoServer | Crear el filtro en Security → Authentication **no alcanza** — hay que agregarlo a una Filter Chain (ej. `web`) para que se aplique. Orden recomendado: `rememberme → <filtro-oidc> → form → anonymous` (`anonymous` siempre último, es el fallback). |
| El login de GeoServer (`http://localhost:8080/geoserver/web/`) falla con `admin`/`geoserver`, y en DevTools → Console aparece un error de CSP tipo `form-action 'self'` con el formulario apuntando a un dominio externo (ej. un túnel de Cloudflare viejo) | **No es un problema de credenciales ni de configuración real** — es una página **cacheada por el browser** de una sesión anterior contra una URL distinta (ej. cuando el despliegue nativo original se exponía vía `cloudflared`). Antes de tocar `PROXY_BASE_URL` o cualquier config de GeoServer, probar en una ventana nueva **InPrivate/Incógnito** (sin cache) — si ahí funciona, confirma que era solo cache, no infra. Reservar la revisión de `[Environment]::GetEnvironmentVariable('PROXY_BASE_URL', 'Machine')` para cuando el problema persista también en una ventana sin cache. |

## Pendiente / bugs menores conocidos (no urgentes)

- `02-Install-ADFS.ps1` usa `$env:COMPUTERNAME` (nombre NetBIOS) para el Federation Service Name
  en vez del hostname DNS completo — funciona gracias al registro DNS agregado a mano, pero es
  frágil si se rearma el farm desde cero.
- `00-Check-Estado.ps1` busca `adfs-oidc-client.json` en `C:\deploy\prototipo-adfs\` en vez de
  `C:\deploy\` (donde el script 03 realmente lo guarda) — reporta falsamente que el script 03 no
  corrió.
