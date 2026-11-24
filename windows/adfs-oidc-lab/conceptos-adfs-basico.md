# AD FS, lo básico — para alguien que conoce OIDC/OAuth2 pero no Windows

Este documento traduce el universo Microsoft (Active Directory, AD FS, "roles" de Windows Server)
a los términos que ya conocés de OIDC/OAuth2. No es exhaustivo — es lo mínimo para entender qué
hace cada script del prototipo y qué significa cada línea de `00-Check-Estado.ps1`.

## 1. Active Directory Domain Services (AD DS) — el directorio de identidades

Es el equivalente, en el mundo Windows, a tener una base de datos central de usuarios/grupos —
como si LDAP (que ya conocés de Open Plugineta) fuera el estándar abierto y **AD DS fuera la
implementación de Microsoft**, con extras propios encima.

- **Dominio**: el "espacio de nombres" de ese directorio — ej. `saltogrande-lab.local`. Todo
  usuario, PC y servidor que pertenece a esa organización vive "dentro" de ese dominio.
- **Controlador de Dominio (DC)**: el servidor que *es* el directorio — guarda la base de datos de
  usuarios y responde las consultas de autenticación. Nuestra VM (`plugineta-windows-test`) **es**
  el DC de `saltogrande-lab.local` desde que corrimos el script 01.
- **PDC Emulator**: un rol histórico dentro del DC (temas de sincronización horaria y
  compatibilidad con versiones viejas de Windows) — en un dominio chico como este, el único DC
  tiene todos los roles, PDC Emulator incluido. No requiere acción de nuestra parte, es solo un
  dato informativo.

**AD DS por sí solo NO habla OIDC ni OAuth2** — es el directorio de identidades, pero el protocolo
con el que lo consultás nativamente es LDAP o Kerberos (protocolos viejos, internos a Windows).
Para que algo externo (como GeoServer) pueda autenticar contra AD DS usando un protocolo estándar
moderno, hace falta una capa encima — ahí entra AD FS.

## 2. AD FS (Active Directory Federation Services) — el IdP

**AD FS es, conceptualmente, lo mismo que Auth0, Okta o Keycloak**: un Identity Provider (IdP) que
se para encima de un directorio de identidades (en este caso AD DS) y expone protocolos estándar
de autenticación federada hacia afuera — SAML, WS-Federation, y lo que nos importa a nosotros:
**OIDC/OAuth2**.

O sea: AD DS tiene los usuarios, AD FS es el servidor que les permite loguearse vía OIDC. Mismo
patrón que si tuvieras una base de usuarios en Postgres y pusieras Keycloak arriba para hablar
OIDC — excepto que acá el "Postgres" es AD DS y el "Keycloak" es AD FS, y ambos son productos de
Microsoft pensados para integrarse entre sí sin fricción.

Conceptos de AD FS que mapean directo a lo que ya conocés:

| Término de AD FS | Equivalente en OIDC/OAuth2 que ya conocés |
|---|---|
| **Discovery endpoint** (`/adfs/.well-known/openid-configuration`) | Exactamente el mismo concepto que cualquier otro IdP OIDC — el JSON con `authorization_endpoint`, `token_endpoint`, `jwks_uri`, etc. |
| **Application Group** | El "proyecto"/agrupador donde registrás un client — como una "app" en el dashboard de Auth0. |
| **Server Application** | El **client OIDC confidencial** (tiene Client Secret) — lo que GeoServer va a usar para el flujo Authorization Code. |
| **Web API** | La definición del **resource server** / audience — a qué API (identificada por un Client ID propio) le vas a dar acceso con el token. |
| **Client ID / Client Secret** | Exactamente lo mismo que en cualquier otro proveedor — se generan al crear la Application Group (esto es lo que hace el script 03). |
| **Claims** | Igual que en cualquier id_token/access_token OIDC — AD FS puede mapear atributos de AD (ej. `sAMAccountName`, grupos) a claims del token. En nuestro diseño casi no los usamos: los roles los resuelve GeoServer por su cuenta vía Role Service JDBC, no leyendo claims del token. |

**Lo nuevo de verdad para vos no es el protocolo (OIDC ya lo conocés) — es la jerga de Windows
Server para instalar y operar el servidor que lo habla.** Eso es lo que cubren los puntos 3-6.

## 3. "Rol de Windows Server" — no es un rol de usuario, es un paquete de software

En Windows Server, un **"Rol"** (`Windows Feature`/`Role`) es simplemente el equivalente a instalar
un paquete grande de software del sistema operativo — como `apt install` de un servicio completo,
no un permiso. "El rol AD FS está instalado" = "el software de AD FS está instalado en este
servidor", nada más. Todavía no significa que esté *configurado* ni corriendo.

`Get-WindowsFeature ADFS-Federation` (chequeo #2 del script `00-Check-Estado.ps1`) solo contesta
eso: ¿el paquete de software de AD FS está instalado en este Windows Server? Puede estar instalado
pero sin configurar todavía (eso es lo que probablemente pasó cuando se cortó la sesión RDP a
mitad del script 02).

## 4. Qué chequea cada línea de `00-Check-Estado.ps1`, en estos términos

| Chequeo | Qué significa en criollo |
|---|---|
| **Dominio** | ¿El directorio de identidades `saltogrande-lab.local` existe y esta VM es su DC? (Ya confirmado del script 01.) |
| **Rol AD FS instalado** | ¿Está instalado el paquete de software de AD FS en Windows? (Paso 1 de 3 del script 02.) |
| **Certificado AD FS** | AD FS necesita un certificado TLS propio para firmar/exponer su endpoint HTTPS — ¿ya se generó uno autofirmado para `saltogrande-lab`? (Paso 2 de 3.) |
| **Cuenta de servicio `svc_adfs`** | AD FS corre como un usuario de servicio dedicado en AD (buena práctica de Windows, como no correr un daemon como root) — ¿ya existe ese usuario? (Paso 3 de 3, previo a armar la granja.) |
| **Granja AD FS ("farm")** | "Granja" = la instancia configurada y operativa de AD FS (el término viene de que en producción puede ser varios servidores balanceados — acá es 1 solo, pero el concepto de "configurar la granja" es el mismo paso sin importar cuántos servidores sean). **Este es el chequeo decisivo**: si responde, AD FS ya está funcionando de punta a punta, con discovery endpoint real. |
| **Servicio `adfssrv`** | El proceso de Windows (como un systemd unit) que corre AD FS — ¿existe y está activo? |
| **Usuarios de prueba / cliente OIDC** | Si ya corrimos los scripts 04 y 03 — usuarios dummy en AD, y el Client ID/Secret ya generado para GeoServer. |

## 5. `svc_adfs` — la cuenta de servicio

No es un usuario humano ni un client OIDC — es la identidad bajo la cual corre el **proceso** de
AD FS (el servicio de Windows `adfssrv`). Mismo patrón que correr un daemon de Linux como
`postgres`/`www-data` en vez de como `root`: separación de privilegios, el servicio tiene su
propia cuenta scopeada a lo que necesita (consultar AD DS para validar logins, manejar las claves
de firma de los tokens), en vez de correr como `Administrator` o `SYSTEM`.

No confundir con el "Server Application" del script 03 (ese sí es el client OIDC que representa a
GeoServer). `svc_adfs` es pura infraestructura — la credencial que `Install-AdfsFarm` usa para
configurar el "Log on as" del servicio, como el usuario de un systemd unit.

## 6. Glosario rápido

- **DC** = Domain Controller = el servidor que es el directorio de identidades.
- **AD DS** = el directorio en sí (usuarios/grupos), protocolo nativo LDAP/Kerberos.
- **AD FS** = el IdP OIDC/SAML que se para encima de AD DS (lo que de verdad nos interesa).
- **"Rol" de Windows Server** = paquete de software instalado, no un permiso.
- **Granja ("farm")** = la instancia configurada de un servicio de Windows Server (acá, AD FS).
- **Application Group / Server Application / Web API** = la jerga de AD FS para "registrar un
  client OIDC" — mismo concepto que en Auth0/Keycloak, otro nombre.
