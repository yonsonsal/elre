# sec-oidc — SUPERADO (2026-12-12), ver sección nueva al final

> **Esto ya no es el mecanismo activo.** Los dos jars de esta carpeta (`gs-sec-oidc-core-2.28-SNAPSHOT.jar`,
> `gs-sec-oidc-web-2.28-SNAPSHOT.jar`) quedan documentados por historial, pero **ya no se montan**
> en `docker-compose.yml`. Reemplazados por el zip completo de la build community, instalado vía
> `COMMUNITY_EXTENSIONS=sec-oidc` — ver "Estado actual" más abajo.

## Por qué el enfoque de 2 jars sueltos no funcionaba

Montar solo `gs-sec-oidc-core`/`gs-sec-oidc-web` (sin sus dependencias) tiraba
`NoClassDefFoundError: org/springframework/security/oauth2/jwt/JwtDecoderFactory` contra la imagen
oficial `docker.osgeo.org/geoserver:2.28.0`. Causa real, confirmada el 2026-12-12: **no era
incompatibilidad de versión, era que faltaban jars** - el módulo necesita además
`nimbus-jose-jwt`, `spring-security-oauth2-client`, `spring-security-oauth2-core`,
`spring-security-oauth2-jose` y `spring-security-oauth2-resource-server`, que la instalación
"manual, 2 jars" nunca copió. El zip completo de la build community sí los trae todos.

## Historial — por qué estos 2 jars estaban commiteados directo (ya no aplica)

GeoServer no publica versiones estables de módulos community (son solo builds nightly, hasta que
se promueven a extensión oficial - ver GSIP-239, apunta a GeoServer 3.0, no a 2.28.x). Se había
detectado que dos builds nightly sucesivas podían ser incompatibles entre sí a nivel de
`config.xml` (`CannotResolveClassException: oauth2LoginAuthentication` - la clase de config del
filtro había cambiado de alias). Por eso en su momento se vendorizaron bytes exactos ya validados
en la VM Windows, en vez de bajar "lo último" cada vez.

Esa precaución tenía sentido **mientras el objetivo era no romper la compatibilidad con un AD FS
real ya validado en Windows**. Dejó de aplicar: este Docker es la matriz/blueprint (el "master"),
no un espejo de la VM Windows - la VM es un borrador descartable y reconstruible desde el Docker
cuando haga falta (Infraestructura como Código: crear y destruir para volver a crear de cero). No
hay ninguna razón para que la versión de `sec-oidc` de este Docker tenga que coincidir con la que
ya está instalada a mano en Windows.

## Estado actual (2026-12-12) — build community completa, instalada vía `COMMUNITY_EXTENSIONS`

- `docker-compose.yml`: `COMMUNITY_EXTENSIONS=${COMMUNITY_EXTENSIONS:-}` (vacío por defecto) +
  `COMMUNITY_PLUGIN_URL` ya apuntando a `https://build.geoserver.org/geoserver/2.28.x/community-latest`.
  `.env` de este checkout tiene `COMMUNITY_EXTENSIONS=sec-oidc`.
- `docker/fetch-community-extensions.sh`: pre-descarga el zip con el nombre que
  `install-extensions.sh` (de la imagen oficial) espera encontrar en
  `server/geoserver/community-plugins-cache/` (ver comentario en ese script - los builds nightly
  usan un sufijo de versión distinto al de la imagen).
- **El zip ya validado queda commiteado pinneado** en
  `server/geoserver/community-plugins-cache/geoserver-2.28.0-sec-oidc-plugin.zip` (excepción
  puntual en `.gitignore`), igual que se hacía antes con los 2 jars sueltos - para que
  `docker compose up` desde un clon nuevo instale exactamente esta build, no lo que
  `community-latest` tenga ese día.
  - SHA-256: `821e8d28343e1f76ed43864ef877f3f8da630b55b19c602509949a41d50183b1`
  - Validado (arranque limpio, sin excepciones, login/Authentication/REST intactos) contra
    `docker.osgeo.org/geoserver:2.28.0` el 2026-12-12.
- **Verificado en vivo**: `docker compose up -d --force-recreate geoserver` con
  `COMMUNITY_EXTENSIONS=sec-oidc` instala el zip sin errores; `WEB-INF/lib` queda con
  `gs-sec-oidc-core-2.28-SNAPSHOT.jar`, `gs-sec-oidc-web-2.28-SNAPSHOT.jar`,
  `nimbus-jose-jwt-9.37.2.jar`, `spring-security-oauth2-{client,core,jose,resource-server}-5.8.16.jar`.
  Login, la pantalla nativa "Authentication" y `UserRoleManagementPage` siguen funcionando sin
  errores después del cambio.

## Si hace falta actualizar la versión

Misma regla que antes, pero ahora el motivo es nada más estabilidad práctica (ya no
"compatibilidad con Windows"): no apuntar a `community-latest` en cada build - congelar el zip
validado, documentar su checksum acá, y solo actualizar cuando haga falta una
funcionalidad/fix específico, re-validando el arranque limpio contra la imagen oficial antes de
reemplazarlo.

## Próximo paso (pendiente, no hecho en este checkpoint)

Esto solo resuelve que las clases de `sec-oidc` **carguen** en el classpath. Falta: crear el
filtro de login OIDC apuntando a un IdP de laboratorio dockerizado (Keycloak, en vez de un AD FS
real inalcanzable desde este Docker), parametrizado 100% por variables de entorno (discovery URI,
client id/secret, etc. - nunca hardcodeado en el `config.xml` del filtro ni completado a mano en
el admin web de GeoServer), para poder reproducir Keycloak → AD FS real cambiando solo valores de
env vars, no config.
