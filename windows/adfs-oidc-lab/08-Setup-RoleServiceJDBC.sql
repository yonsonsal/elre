-- Fase 0 - Prototipo AD FS real
-- Fase C: schema del Role Service JDBC de GeoServer (roles + permisos jerarquicos por usuario).
-- Ver plan-prototipo-validacion-oidc.md, Pasos 1 y 3, y 09-Configure-RoleService-DataSecurity.md
-- para la parte de configuracion manual en el admin de GeoServer que sigue a este script.
--
-- Correr en la VM de laboratorio DESPUES de 07-Create-AdminTestUsers.ps1 (necesita que
-- usuario1..usuario5 ya existan en AD), conectado como el superusuario 'postgres':
--   psql -U postgres -d gis_database -f C:\deploy\08-Setup-RoleServiceJDBC.sql
--
-- Por que como 'postgres' y no como 'geoserver_user': Postgres 15+ revoca CREATE sobre el schema
-- public a roles no-owner por default. Se crean las tablas como superusuario y se le hace GRANT
-- explicito a geoserver_user (el usuario que ya usa el datasource JNDI, ver Deploy-GeoServer.ps1).

CREATE TABLE IF NOT EXISTS roles (
    name   varchar(64) NOT NULL PRIMARY KEY,
    parent varchar(64)
);

CREATE TABLE IF NOT EXISTS role_props (
    rolename  varchar(64) NOT NULL,
    propname  varchar(64) NOT NULL,
    propvalue varchar(2048),
    PRIMARY KEY (rolename, propname)
);

CREATE TABLE IF NOT EXISTS user_roles (
    username varchar(128) NOT NULL,
    rolename varchar(64) NOT NULL,
    PRIMARY KEY (username, rolename)
);

-- Roles del workspace de prueba "workspace-demo"/"workspace-demo-4326" (jerarquia por "parent":
-- demo_w y demo_a heredan todo lo del rol que tienen como padre, GeoServer resuelve la herencia
-- solo, no hace falta listar los 3 roles en cada regla de Data Security).
INSERT INTO roles (name, parent) VALUES
    ('demo_r', NULL),
    ('demo_w', 'demo_r'),
    ('demo_a', 'demo_w')
ON CONFLICT (name) DO NOTHING;

-- Rol de administrador GLOBAL de GeoServer (independiente de la jerarquia de arriba - NO es lo
-- mismo que demo_a, que solo administra el workspace de prueba). Este nombre es el que se setea
-- despues como "Administrator role" al crear el Role Service JDBC en el admin de GeoServer -
-- asi es como GeoServer lo mapea al rol de sistema ROLE_ADMINISTRATOR (no existe una fila
-- literal "ROLE_ADMINISTRATOR" - ver docs.geoserver.org/main/en/user/security/usergrouprole/roleservices/).
INSERT INTO roles (name, parent) VALUES
    ('ADMIN', NULL)
ON CONFLICT (name) DO NOTHING;

-- Asignacion usuario -> rol. El username tiene que ser EXACTAMENTE el que GeoServer resuelve del
-- claim oidcUserNameAttribute=upn del filtro OIDC - que es el UPN completo
-- (usuarioN@saltogrande-lab.local), NO el sAMAccountName corto (usuarioN). Confirmado
-- empiricamente: con el username corto, todos los usuarios caian en el caso fail-safe (autentican
-- pero no ven nada), indistinguible de "sin rol asignado a proposito" como usuario3.
--
-- usuario1: solo lectura | usuario2: lectura+escritura | usuario3: SIN rol (fail-safe, a proposito)
-- usuario4: admin SOLO del workspace de prueba | usuario5: admin GLOBAL de GeoServer
INSERT INTO user_roles (username, rolename) VALUES
    ('usuario1@saltogrande-lab.local', 'demo_r'),
    ('usuario2@saltogrande-lab.local', 'demo_w'),
    ('usuario4@saltogrande-lab.local', 'demo_a'),
    ('usuario5@saltogrande-lab.local', 'ADMIN')
ON CONFLICT (username, rolename) DO NOTHING;

GRANT SELECT, INSERT, UPDATE, DELETE ON roles, role_props, user_roles TO geoserver_user;

-- Verificacion rapida
SELECT * FROM roles ORDER BY name;
SELECT * FROM user_roles ORDER BY username;
