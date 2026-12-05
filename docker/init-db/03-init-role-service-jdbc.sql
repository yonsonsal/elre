-- Mirror Dockerizado del Role Service JDBC validado en el laboratorio AD FS nativo (VM Windows) -
-- ver windows/adfs-oidc-lab/08-Setup-RoleServiceJDBC.sql (version original) y
-- windows/adfs-oidc-lab/09-Configure-RoleService-DataSecurity.md para el contexto completo.
--
-- Esto es un "sabor" alternativo de autenticacion (AD FS/OIDC + roles JDBC), no reemplaza el LDAP
-- existente (ROLE_GIS_VIEWERS/ROLE_GIS_EDITORS/ROLE_GIS_ADMINS en security/layers.properties
-- siguen intactos) - ambos esquemas coexisten en el mismo data_dir.
--
-- IMPORTANTE: user_roles se deja VACIA a proposito. Todavia no hay forma de loguearse via OIDC en
-- este stack Docker (el filtro OIDC y los jars sec-oidc siguen pausados - ver el plan de
-- Dockerizacion de OIDC), asi que cargar usuario1..usuario5 ficticios aca seria dato muerto sin
-- forma de probarse. Cuando se retome esa fase, cargar ahi los usuarios reales con el mismo
-- formato de username que resuelva el IdP que se use en ese momento (en el laboratorio real fue el
-- UPN completo de AD FS, usuarioN@dominio - puede variar segun el IdP).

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

-- Misma jerarquia validada en el laboratorio: demo_w y demo_a heredan de su "parent".
INSERT INTO roles (name, parent) VALUES
    ('demo_r', NULL),
    ('demo_w', 'demo_r'),
    ('demo_a', 'demo_w')
ON CONFLICT (name) DO NOTHING;

-- Rol de administrador GLOBAL de GeoServer - se mapea a ROLE_ADMINISTRATOR via el campo
-- adminRoleName del propio Role Service (ver security/role/jdbc_role_service/config.xml), no por
-- ser una fila con un nombre magico.
INSERT INTO roles (name, parent) VALUES
    ('ADMIN', NULL)
ON CONFLICT (name) DO NOTHING;

GRANT SELECT, INSERT, UPDATE, DELETE ON roles, role_props, user_roles TO geoserver_user;
