# Perfiles de autenticación

Este Docker es uno solo (mismo `docker-compose.yml`, misma imagen de GeoServer). Lo que cambia
entre clientes/entornos es **con qué perfil lo corrés** — nunca hay que duplicar el proyecto ni
mantener dos docker-compose distintos.

Regla de fondo: **nunca hay más de un provider de autenticación activo a la vez**. Las dos
configuraciones (LDAP y JDBC/OIDC) están siempre definidas en el `data_dir` — esto no es "borrar"
una para prender la otra, es una perilla que decide cuál queda enchufada.

## Los dos perfiles

| | `ldap` (default/genérico) | `oidc` |
|---|---|---|
| Role Service activo | `ldap-roles` | `jdbc_role_service` |
| Login | Usuario/contraseña contra OpenLDAP | OIDC/SSO contra un IdP externo |
| IdP | — (LDAP es el propio directorio) | **Keycloak** acá en Docker (laboratorio) / **AD FS real** en el despliegue Windows nativo del cliente |
| Servicios que arrancan además de `db`+`geoserver` | `ldap`, `ldap-admin` | `keycloak` |
| Para qué sirve | Perfil genérico de Open Plugineta, cualquier instalación simple | Variante de un cliente específico (Salto Grande) cuyo despliegue real es Windows nativo + AD FS — acá se prueba y se valida con Keycloak como sustituto de laboratorio, sin depender de un AD FS real inalcanzable desde Docker |

El perfil `oidc` es el mismo Docker, no una rama aparte: cuando haga falta recrear
el entorno real de ese cliente (Windows nativo + AD FS real), se parte de este mismo Docker y
solo se reemplazan las variables de entorno `OIDC_*` (ver más abajo) por las del AD FS real — nunca
se reconfigura nada a mano ni se edita el filtro.

## Cómo correr cada perfil

### Perfil `ldap` (default)

```bash
# .env ya trae COMPOSE_PROFILES=ldap por defecto
./docker/select-auth-profile.sh   # pone ldap-roles como Role Service activo, sin oidc-login en el chain
docker compose up -d
```

Arrancan: `db`, `geoserver`, `ldap`, `ldap-admin`. Login con usuarios LDAP (`admin_gis`/`admin123`,
etc. - ver README principal).

### Perfil `oidc` (Keycloak de laboratorio)

```bash
# en .env: COMPOSE_PROFILES=oidc
./docker/select-auth-profile.sh   # pone jdbc_role_service activo + genera el filtro oidc-login
docker compose up -d
```

Arrancan: `db`, `geoserver`, `keycloak` (NO `ldap`/`ldap-admin`). Login con los 5 usuarios de
laboratorio del realm `plugineta-lab` (ver `server/keycloak/import/plugineta-lab-realm.json` y
`propuesta/plan-mvp-roles-auditoria.md` para la lista completa usuario/rol).

### Cambiar de un perfil a otro

1. Editar `COMPOSE_PROFILES` en `.env` (`ldap` o `oidc`).
2. Correr `./docker/select-auth-profile.sh` (actualiza `security/config.xml`, y si corresponde el
   filtro OIDC).
3. `docker compose up -d --force-recreate geoserver` (y `keycloak`/`ldap` según el perfil nuevo -
   Compose ya se encarga de no arrancar los del perfil anterior).

No hace falta `docker compose down` entre perfiles - los contenedores del perfil que no está
activo simplemente no se levantan; si ya estaban corriendo de una corrida anterior con el otro
perfil, pararlos a mano (`docker compose stop ldap ldap-admin` o `docker compose stop keycloak`,
según cuál sobre).

## Qué hace cada script

- **`docker/select-auth-profile.sh`**: copia
  `server/geoserver/auth-profiles/<perfil>/security-config.xml` →
  `server/geoserver/data_dir/security/config.xml` (role service activo + filtros del chain `web`).
  Si el perfil es `oidc`, además corre `render-oidc-filter-config.sh`.
- **`docker/render-oidc-filter-config.sh`**: genera
  `security/filter/oidc-login/config.xml` desde su `.template`, sustituyendo las variables
  `OIDC_*` de `.env` (GeoServer no sustituye `${VAR}` en este archivo en particular - ver
  comentario en el script y en `plan-mvp-roles-auditoria.md`).
- **`docker/fetch-community-extensions.sh`**: pre-descarga el zip de `sec-oidc` (solo hace falta
  correrlo si se cambia de versión - el zip validado ya queda commiteado, ver
  `server/geoserver/vendor/sec-oidc/README.md`).

## Para apuntar a un AD FS real (en vez de Keycloak)

El filtro (`security/filter/oidc-login/config.xml.template`) es genérico - nunca nombra un IdP
concreto. Para apuntar a un AD FS real en vez de a Keycloak, solo hay que redefinir en `.env` las
mismas variables `OIDC_*` con las URLs/credenciales del AD FS real, y volver a correr
`./docker/select-auth-profile.sh`:

- `OIDC_CLIENT_ID` / `OIDC_CLIENT_SECRET`: los del registro de la app en el AD FS real.
- `OIDC_USERNAME_ATTRIBUTE`: probablemente `upn` en AD FS (no `preferred_username` como Keycloak).
- `OIDC_DISCOVERY_URI` / `OIDC_AUTHORIZATION_URI` / `OIDC_LOGOUT_URI`: URLs públicas del AD FS real
  (alcanzables desde el navegador del usuario).
- `OIDC_TOKEN_URI` / `OIDC_USERINFO_URI` / `OIDC_JWKS_URI`: en un AD FS real normalmente son la
  MISMA URL pública que las de arriba (no hay split navegador/red-interna como con Keycloak en
  Docker - ese split es un detalle de que Keycloak corre en este mismo Docker, no algo del
  protocolo OIDC en sí).
- `OIDC_REDIRECT_URI` / `OIDC_BASE_REDIRECT_URI`: la URL pública real donde corra ese GeoServer
  (no `localhost`).

El `roleServiceName` (`jdbc_role_service`) y la tabla `user_roles` no cambian - son independientes
del IdP.
