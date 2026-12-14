import json

from qgis.core import QgsApplication, QgsAuthMethodConfig

from ..servicios.serviciosRest import ServiciosRest
from ..utilidades.logger import SafePluginLogger

logger = SafePluginLogger.init_logger()

class FuncionesAutenticacion:

    # Id fijo (no "uno por usuario" como en LDAP): en el momento de crear esta config todavia no
    # sabemos el username real, recien se sabe despues del login (ver obtenerUsernameOidc).
    OIDC_AUTHCFG_ID = "plugineta_oidc_session"

    # Que camino de autenticacion esta activo en esta sesion del plugin - lo consulta
    # ServiciosCapas._obtenerPassword para decidir si arma una CredencialOidc o busca una
    # password real. "ldap" por default: mismo comportamiento que siempre si nunca se usa SSO.
    modoActivo = "ldap"

    @staticmethod
    def cargarAutenticacionBasic(username, password):
        am = QgsApplication.authManager()
        namesAU = [name for name in am.availableAuthMethodConfigs().keys()]

        if username in namesAU:
            # Eliminar la configuración de autenticación
            am.removeAuthenticationConfig(username)

        #Creamos la configuración de autenticación
        cfg = QgsAuthMethodConfig()
        cfg.setId(username)
        cfg.setName(username)
        cfg.setMethod('Basic')
        cfg.setConfig('username', username)
        cfg.setConfig('password', password)
        am.storeAuthenticationConfig(cfg)
        FuncionesAutenticacion.modoActivo = "ldap"

    @staticmethod
    def cargarAutenticacionOAuth2(oidcConfig):
        """oidcConfig: dict devuelto por ConfigProperties.getOidcConfig (clientId,
        authorizationUrl, tokenUrl, refreshTokenUrl, scope, redirectHost, redirectPort). Crea (o
        actualiza) una unica QgsAuthMethodConfig tipo OAuth2 con id fijo OIDC_AUTHCFG_ID.

        La estructura del JSON ("oauth2config") esta calcada de una configuracion real armada a
        mano en QGIS y validada de punta a punta contra Keycloak (login interactivo + WFS-T) - ver
        docs/plan-oidc-bearer-geoserver.md, seccion "Lado QGIS". Los valores fijos (accessMethod,
        configType, grantFlow=3 para Codigo de Autorizacion+PKCE, persistToken) son los que se
        probaron que funcionan, no valores arbitrarios - no cambiarlos sin volver a validar a mano.

        Devuelve el id de la config (= OIDC_AUTHCFG_ID), para usar despues como authConfigId de
        las capas WFS/WMS."""
        am = QgsApplication.authManager()
        authcfg = FuncionesAutenticacion.OIDC_AUTHCFG_ID
        yaExistia = authcfg in am.availableAuthMethodConfigs()

        cfg = QgsAuthMethodConfig()
        if yaExistia:
            am.loadAuthenticationConfig(authcfg, cfg, True)
        cfg.setId(authcfg)
        cfg.setName("Plugineta SSO")
        cfg.setMethod('OAuth2')

        oauth2json = {
            "accessMethod": 0,
            "apiKey": None,
            "clientId": oidcConfig["clientId"],
            "clientSecret": "",
            "configType": 1,
            "customHeader": None,
            "description": "",
            "extraTokens": {},
            "grantFlow": 3,
            "id": authcfg,
            "name": "Plugineta SSO",
            "objectName": "",
            "password": None,
            "persistToken": True,
            "queryPairs": {},
            "redirectHost": oidcConfig["redirectHost"],
            "redirectPort": int(oidcConfig["redirectPort"]),
            "redirectUrl": None,
            "refreshTokenUrl": oidcConfig["refreshTokenUrl"],
            "requestTimeout": 60,
            "requestUrl": oidcConfig["authorizationUrl"],
            "scope": oidcConfig["scope"],
            "tokenUrl": oidcConfig["tokenUrl"],
            "username": None,
            "version": 1,
        }
        cfg.setConfig('oauth2config', json.dumps(oauth2json))

        if yaExistia:
            am.updateAuthenticationConfig(cfg)
        else:
            am.storeAuthenticationConfig(cfg)

        FuncionesAutenticacion.modoActivo = "oidc"
        return authcfg

    @staticmethod
    def cerrarSesionOidc():
        """Borra la QgsAuthMethodConfig de SSO (si existe) - sin esto, "persistToken": true hace
        que QGIS reutilice el token guardado indefinidamente, sin volver a pedir login nunca mas,
        incluso para un usuario distinto. Se llama al "Volver a Autenticar" del dialogo, asi
        cambiar de usuario (o simplemente cerrar sesion) siempre fuerza un login real nuevo -
        cargarAutenticacionOAuth2 la vuelve a crear de cero la proxima vez que haga falta."""
        am = QgsApplication.authManager()
        if FuncionesAutenticacion.OIDC_AUTHCFG_ID in am.availableAuthMethodConfigs():
            am.removeAuthenticationConfig(FuncionesAutenticacion.OIDC_AUTHCFG_ID)

    @staticmethod
    def obtenerUsernameOidc(userinfoUrl, usernameClaim):
        """Pide el endpoint userinfo del IdP (Keycloak hoy, AD FS real en la variante Windows
        nativo) usando la config OAuth2 de arriba - si todavia no hay un token valido, esto es lo
        que dispara el login interactivo (navegador), QGIS lo maneja solo y esta llamada espera a
        que termine. Devuelve el username real (claim configurable, default preferred_username) -
        se usa como "userLogin" de ahi en mas, igual que el username de LDAP. None si fallo."""
        info = ServiciosRest.invocarRestGetBearer(userinfoUrl, FuncionesAutenticacion.OIDC_AUTHCFG_ID)
        if info is None:
            return None
        return info.get(usernameClaim)
