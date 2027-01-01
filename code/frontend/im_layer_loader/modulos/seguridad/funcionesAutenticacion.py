import json
import time

from qgis.core import QgsApplication, QgsAuthMethodConfig, QgsNetworkAccessManager
from qgis.PyQt.QtCore import QUrl, Qt
from qgis.PyQt.QtGui import QDesktopServices
from qgis.PyQt.QtWidgets import QMessageBox, QApplication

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
        logger.info(f"[diag-authcfg] cargarAutenticacionOAuth2 - yaExistia={yaExistia}")

        # Defensivo (29/12/2026, para descartar una hipotesis concreta): borrar el authcfg a mano
        # desde Opciones de QGIS llama a removeAuthenticationConfig(), pero NO a
        # clearCachedConfig() - el unico paso que de verdad limpia el cache en memoria del token
        # ("OAuth2Bundle", ver cerrarSesionOidc). Si el usuario borro la config manualmente (no via
        # "Volver a Autenticar"), un token viejo podria seguir cacheado en memoria bajo el mismo id
        # fijo. Llamarlo aca, siempre, no tiene costo si no hay nada cacheado.
        am.clearCachedConfig(authcfg)
        # Defensivo (31/12/2026, ver cerrarSesionOidc punto 6): el cache de autenticacion de Qt
        # (QNetworkAccessManager, no QgsAuthManager) puede quedar marcando un host como "requiere
        # autenticacion" sin TTL, por CUALQUIER intento fallido anterior en esta misma sesion de
        # QGIS (no solo los que pasan por nuestro cerrarSesionOidc) - confirmado en vivo que eso
        # rompia TODO login nuevo de forma sostenida hasta limpiarlo a mano. Barato, sin costo si no
        # hay nada cacheado.
        QgsNetworkAccessManager.instance().clearAccessCache()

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
    def cerrarSesionOidc(oidcConfig=None):
        """Cierre de sesion SSO real - son 3 pasos, no uno solo (confirmado en vivo 2026-12-23,
        ver docs/plan-ux-identidad-login-qgis.md):

        1. am.clearCachedConfig(authcfg): el metodo OAuth2 de QGIS mantiene su PROPIO cache en
           memoria del token obtenido ("OAuth2Bundle" en el codigo fuente de QGIS), separado de la
           QgsAuthMethodConfig persistida y indexado por el MISMO id de config. Como siempre usamos
           el id fijo OIDC_AUTHCFG_ID, borrar y recrear la config (paso 2) nunca tocaba ese cache -
           el token viejo sobrevivia indefinidamente. Sin este paso, nada de lo demas alcanza.
        2. am.removeAuthenticationConfig(authcfg): borra la config persistida (lo que ya haciamos).
        3. Logout del lado de Keycloak (abre el navegador brevemente): sin esto, aunque QGIS este
           impecable, Keycloak sigue teniendo una sesion SSO activa en el navegador y el PROXIMO
           login interactivo re-loguea solo, sin pedir usuario/contraseña, al mismo usuario de
           antes. confirmado que el endpoint de logout de Keycloak funciona solo con client_id
           (sin id_token_hint - QGIS no expone el id_token obtenido via configMap(), se confirmo
           vacio en vivo) - no hace falta ninguna credencial de admin para este paso, es el
           mecanismo estandar de OIDC (RP-Initiated Logout).

        4. URL de logout PELADA, sin parametros (confirmado en vivo 2026-12-30 - ver
           docs/plan-ux-identidad-login-qgis.md): mandar "client_id" + "post_logout_redirect_uri"
           salta la pantalla de confirmacion propia de Keycloak y le dice "cerra la sesion que
           tenga este navegador AHORA" sin esperar nada - si ese pedido (disparado por el
           navegador, fuera de nuestro control) tarda en llegar al servidor mas de lo que tarda un
           login nuevo en completarse, termina cerrando la sesion NUEVA en vez de la vieja
           (confirmado: el token nuevo quedaba rechazado por Keycloak con "Token verification
           failed" - la sesion ya no existia). La URL pelada, en cambio, devuelve la propia pagina
           de confirmacion de Keycloak ("Logging out", boton "Logout" real, POST a
           logout/logout-confirm) - el cierre de sesion ocurre reten en el momento exacto de ese
           click, dandonos un punto de sincronizacion confiable sin inventar ninguna espera.

        5. Espera corta adicional DESPUES de que el usuario confirma el OK (confirmado en vivo
           2026-12-31): el click real en el boton "Logout" de Keycloak no alcanza solo - incluso
           confirmando ese click, un login inmediatamente despues puede fallar (log real: reintento
           a los pocos segundos fallo, esperar "un ratito" lo soluciono). Sin "id_token_hint" (QGIS
           no lo expone) no hay forma de saber con certeza cuando termino de verdad el logout del
           lado del servidor, asi que esto sigue siendo una mitigacion probabilistica, no una
           garantia - reduce la ventana de la carrera, no la elimina.

        6. QgsNetworkAccessManager.clearAccessCache() (confirmado en vivo 2026-12-31, log
           plugineta_logs_092): capa de caché DISTINTA a todo lo anterior - no es de QGIS
           (QgsAuthManager) ni del caché de capacidades WFS, es la propia de Qt
           (QNetworkAccessManager, doc.qt.io/qt-6/qnetworkaccessmanager.html - "Flushes the
           internal cache of authentication data and network connections"). A diferencia de las
           otras dos, esta NO tiene TTL: si queda en estado "este host no autentica", ninguna
           espera la cura - se confirmo en vivo un caso que fallaba sostenido (fallos instantaneos
           de 0.03-0.07s, "Host requires authentication") durante mas de 2 minutos sin resolverse
           solo, y que el boton manual de QGIS (Configuracion > Red > "Limpiar cache de
           autenticacion de conexion") lo arreglaba al toque. Se automatiza aca para no depender de
           que el usuario vaya a buscarlo a mano.
        """
        am = QgsApplication.authManager()
        authcfg = FuncionesAutenticacion.OIDC_AUTHCFG_ID
        am.clearCachedConfig(authcfg)
        if authcfg in am.availableAuthMethodConfigs():
            am.removeAuthenticationConfig(authcfg)
        QgsNetworkAccessManager.instance().clearAccessCache()

        if oidcConfig and oidcConfig.get("logoutUrl"):
            QDesktopServices.openUrl(QUrl(oidcConfig["logoutUrl"]))
            QMessageBox.information(
                None, "Cerrando sesión",
                "Se abrió el navegador para cerrar la sesión de inicio de sesión único.\n\n"
                "Hacé click en el botón 'Logout' de esa página y esperá a que confirme el cierre "
                "de sesión. Recién entonces apretá OK acá para continuar.")
            # Margen extra despues de la confirmacion del usuario - no es instantaneo del todo del
            # lado del servidor ni con el click real confirmado (ver punto 5 de arriba).
            QApplication.setOverrideCursor(Qt.WaitCursor)
            try:
                time.sleep(3.0)
            finally:
                QApplication.restoreOverrideCursor()
            # Limpieza final del cache de Qt una vez confirmado el logout real - cubre el caso en
            # que el propio intento fallido (mientras la sesion vieja todavia colgaba) haya dejado
            # a Qt con el host marcado como "requiere autenticacion" (ver punto 6 de arriba).
            QgsNetworkAccessManager.instance().clearAccessCache()

    @staticmethod
    def logEstadoAuthcfg(etiqueta):
        """Loguea el contenido REAL (no supuesto) de la QgsAuthMethodConfig del authcfg fijo -
        pedido explicito (29/12/2026) para comparar objetivamente el objeto en un intento que
        falla vs uno que funciona, en vez de asumir que es "solo config estatica sin tokens"."""
        am = QgsApplication.authManager()
        authcfg = FuncionesAutenticacion.OIDC_AUTHCFG_ID
        existe = authcfg in am.availableAuthMethodConfigs()
        if not existe:
            logger.info(f"[diag-authcfg] {etiqueta} - '{authcfg}' no existe en availableAuthMethodConfigs()")
            return
        cfg = QgsAuthMethodConfig()
        am.loadAuthenticationConfig(authcfg, cfg, True)
        logger.info(
            f"[diag-authcfg] {etiqueta} - id={cfg.id()} name={cfg.name()} method={cfg.method()} "
            f"isValid={cfg.isValid()} configMap={dict(cfg.configMap())}")

    @staticmethod
    def obtenerUsernameOidc(userinfoUrl, usernameClaim):
        """Pide el endpoint userinfo del IdP (Keycloak hoy, AD FS real en la variante Windows
        nativo) usando la config OAuth2 de arriba - si todavia no hay un token valido, esto es lo
        que dispara el login interactivo (navegador), QGIS lo maneja solo y esta llamada espera a
        que termine. Devuelve el username real (claim configurable, default preferred_username) -
        se usa como "userLogin" de ahi en mas, igual que el username de LDAP. None si fallo."""
        FuncionesAutenticacion.logEstadoAuthcfg("antes de obtenerUsernameOidc")
        info = ServiciosRest.invocarRestGetBearer(userinfoUrl, FuncionesAutenticacion.OIDC_AUTHCFG_ID)
        FuncionesAutenticacion.logEstadoAuthcfg("despues de obtenerUsernameOidc")
        if info is None:
            return None
        return info.get(usernameClaim)
