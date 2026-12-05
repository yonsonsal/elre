# Fase C — Configurar Role Service JDBC y Data Security (pasos manuales)

Esto sigue a `08-Setup-RoleServiceJDBC.sql`. Son clicks en la UI web del admin de GeoServer, no
hay forma de scriptearlo en PowerShell — por eso queda documentado acá en vez de automatizado.
Una vez hecho, correr `10-Test-RoleAccess.ps1` para validar todo de punta a punta.

## 1. Alta del Role Service JDBC

`http://localhost:8080/geoserver/web/` → login `admin`/`geoserver` (el admin local, no toca este
cambio) → **Security → Role Services → Add new**.

| Campo | Valor |
|---|---|
| Role Service Type | **JDBC** |
| Name | `jdbc_role_service` |
| Administrator role | `ADMIN` |
| Group administrator role | `ADMIN` (no se usa en la práctica — no hay `group_roles` cargada, pero GeoServer no deja este campo vacío si ya existe `ADMIN` como única opción) |
| JNDI | sin marcar |
| Driver class name | `org.postgresql.Driver` |
| Connection URL | `jdbc:postgresql://localhost:5432/gis_database` |
| User name | `geoserver_user` |
| Password | `geoserver_pass` |
| Create database tables | **sin marcar** — las tablas ya las creó el script 08. Si se marca, GeoServer intenta recrear el schema con `rolesddl.xml`/`rolesdml.xml` por defecto, pisando lo que ya está cargado. |

Apretar **Test Connection** (debe decir éxito) y **Save**.

**No cambiar el "Active Role Service" global** (Security → Settings) — ese sigue siendo `default`,
el que usa el login local `admin`/`geoserver`. Cambiarlo acá arriesga dejarte sin acceso al admin
si algo falla. El Role Service nuevo se asocia solo al filtro OIDC, paso siguiente.

## 2. Apuntar el filtro `adfs-oidc` al nuevo Role Service

**Security → Authentication → Authentication Filters → `adfs-oidc`** → campo **Role Service**
(hoy dice `default`) → cambiar a `jdbc_role_service` → **Save**.

## 3. Reglas de Data Security

**Security → Data** → **Add new rule**, repetir 6 veces (3 modos × 2 workspaces de prueba):

| Workspace | Layer | Access mode | Roles |
|---|---|---|---|
| `workspace-demo` | `*` | Read | `demo_r` |
| `workspace-demo` | `*` | Write | `demo_w` |
| `workspace-demo` | `*` | Admin | `demo_a` |
| `workspace-demo-4326` | `*` | Read | `demo_r` |
| `workspace-demo-4326` | `*` | Write | `demo_w` |
| `workspace-demo-4326` | `*` | Admin | `demo_a` |

No hace falta listar `demo_w`/`demo_a` en la regla de Read, ni `demo_a` en la de Write — la
jerarquía `demo_r ← demo_w ← demo_a` definida en `roles.parent` (script 08) ya hace que un usuario
con `demo_w` "tenga" también `demo_r`, y así sucesivamente. GeoServer resuelve la herencia solo.

## Resultado esperado por usuario (ver `08-Setup-RoleServiceJDBC.sql` para la asignación)

| Usuario | Rol | Qué debería pasar |
|---|---|---|
| `usuario1` | `demo_r` | Ve y previsualiza las capas de ambos workspaces, no puede editar (WFS-T falla) |
| `usuario2` | `demo_w` | Ve, previsualiza y edita (WFS-T funciona) |
| `usuario3` | *(ninguno)* | Autentica contra AD FS pero no ve ninguna capa de estos workspaces (fail-safe) |
| `usuario4` | `demo_a` | Administra Data Security de **solo** estos 2 workspaces — no ve Security global ni otros workspaces |
| `usuario5` | `ADMIN` | Admin global — ve todo igual que `admin`/`geoserver` local, incluida la sección Security completa |

## Gotchas encontrados validando esto

- **`ROLE_ADMINISTRATOR` no es una fila de la tabla `roles`.** Es un rol de sistema que GeoServer
  mapea desde el rol que se ponga en el campo "Administrator role" del propio Role Service — por
  eso `ADMIN` en la tabla se comporta como admin global, no por su nombre, sino por estar
  configurado ahí. Ver `docs.geoserver.org/main/en/user/security/usergrouprole/roleservices/`.
- **El username real resuelto por `oidcUserNameAttribute=upn` es el UPN completo**
  (`usuarioN@saltogrande-lab.local`), no el `sAMAccountName` corto — confirmar esto con
  "Welcome, ..." en la esquina superior derecha del admin tras loguear, o en
  `C:\geoserver_data\logs\geoserver.log`, antes de cargar `user_roles` con el formato que no es.
- **Cambios de rol son "en caliente"**: un `INSERT`/`UPDATE`/`DELETE` directo en `user_roles` no
  necesita reiniciar Tomcat/GeoServer — el próximo login (sesión nueva, no refresh de una sesión
  ya abierta) ya lo refleja. Confirmado explícitamente como parte de la validación de este paso.

## ⚠️ Gap de alcance contra el pliego (no bloquea el prototipo, pendiente antes de presentación)

Todo lo de arriba se gestiona con SQL directo contra `user_roles`/`roles`. El pliego exige que
esto se resuelva desde una pantalla propia de la aplicación, sin acceso técnico a la base y sin
depender de grupos de Active Directory — ver memoria `pliego_gestion_roles_ui.md` y la sección
correspondiente en `plan-prototipo-validacion-oidc.md`. Queda anotado, no resuelto en este
prototipo de laboratorio.
