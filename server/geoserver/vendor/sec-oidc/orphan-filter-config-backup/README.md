# Backup: filtro huérfano "adfs-oidc"

`adfs-oidc/config.xml` (copia de `server/geoserver/data_dir/security/filter/adfs-oidc/`, sacada
de ahí el 2026-12-12) es el filtro `oauth2LoginAuthentication` que quedó configurado apuntando al
tenant real de AD FS (de la prueba en la VM Windows), pero sin la clase Java que lo representa
cargada en este Docker (`gs-sec-oidc-core/web-2.28-SNAPSHOT.jar` están comentados en
`docker-compose.yml` - ver el README del directorio padre).

No estaba enganchado a ningún filter chain activo (`security/config.xml`), pero GeoServer igual
intenta deserializar TODOS los `security/filter/*/config.xml` al listar filtros - lo que rompía
la pantalla nativa "Authentication" y el logout con `CannotResolveClassException:
oauth2LoginAuthentication`.

Se saco de `security/filter/` para estabilizar este Docker mientras se prueba la UI de
roles/usuarios (no relacionado). Restaurar (o reemplazar por una version apuntando a Keycloak)
cuando se retome el Paso B del plan de estabilizacion: agregar un IdP OIDC de laboratorio
(Keycloak) a este docker-compose para poder probar el ciclo completo sin depender del AD FS real.
