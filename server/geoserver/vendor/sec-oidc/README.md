# sec-oidc vendorizado

Estos dos jars (`gs-sec-oidc-core-2.28-SNAPSHOT.jar`, `gs-sec-oidc-web-2.28-SNAPSHOT.jar`) son el
modulo community `sec-oidc` de GeoServer, necesario para el login OIDC contra AD FS (ver
`windows/adfs-oidc-lab/`).

## Por que estan commiteados directo y no se descargan en build time

GeoServer no publica versiones estables de modulos community (son solo builds nightly de la
rama, hasta que se promueven a extension oficial - ver GSIP-239, que apunta a GeoServer 3.0, no a
la serie 2.28.x que usa este proyecto). `COMMUNITY_EXTENSIONS=sec-oidc` +
`docker/fetch-community-extensions.sh` bajan "lo ultimo de la rama" en ese momento - probado en la
practica (2026-12-05): el build de hace ~2 semanas (el que quedo instalado y validado en el
laboratorio Windows) y el de ese dia ya NO eran compatibles entre si (el mas nuevo ni siquiera
podia leer el `config.xml` del mas viejo - `CannotResolveClassException: oauth2LoginAuthentication`,
la clase de configuracion del filtro cambio de nombre/alias en el medio).

Por eso estos dos jars son **exactamente los mismos bytes** que estan instalados y funcionando en
la VM de laboratorio (`plugineta-windows-test`) - confirmado por checksum:

- `gs-sec-oidc-core-2.28-SNAPSHOT.jar`: `e4b2e69f23f2e5bc5699295a6cf7219345f1a11212855dd9cd42430177a71af0`
- `gs-sec-oidc-web-2.28-SNAPSHOT.jar`: `90e692e15714dc2ae8d6f19df04a16bd9cb12adeeaba0b93ca00e5ba629d8dcb`

Se montan directo en `WEB-INF/lib` desde `docker-compose.yml`, mismo patron que
`PluginetaGeoserverExt.jar`/`GeoMvdCoreAPI.jar` - no dependen de `INSTALL_EXTENSIONS`/
`COMMUNITY_EXTENSIONS` para instalarse.

## Si hace falta actualizar la version

No actualizar "porque si" apuntando a `community-latest` de nuevo - eso es exactamente lo que
causo esta discrepancia. Actualizar solo si:
1. Se necesita una funcionalidad/fix especifico de una version mas nueva, y
2. Se vuelve a validar manualmente que el login contra AD FS sigue funcionando con la version
   nueva (no asumir que es compatible solo porque "es la misma rama 2.28.x").

Verificar siempre el checksum despues de reemplazar estos archivos y actualizar este README.
