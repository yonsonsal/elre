from qgis.core import QgsVectorLayer, QgsRasterLayer
from qgis.core import QgsProject
from qgis.core import QgsDataSourceUri
from qgis.core import QgsNetworkAccessManager
from qgis.PyQt.QtNetwork import QNetworkRequest
import time

from .aplicaciones.aplicaciones import Aplicaciones
from .seguridad.funcionesAutenticacion import FuncionesAutenticacion
from .servicios.geoserverApi import GeoserverApi
from .servicios.serviciosCapas import ServiciosCapas
from .servicios.serviciosRest import CredencialOidc, ServiciosRest
from .utilidades.funcionesExportacion import FuncionesExportacion
from .utilidades.funcionesMapa import FuncionesMapa
from .properties.configProperties import ConfigProperties
from .utilidades.logger import SafePluginLogger

logger = SafePluginLogger.init_logger()


class _DiagNetworkLogger:
    """Engancha las señales de bajo nivel de QgsNetworkAccessManager (las mismas que alimentan el
    panel "Herramientas de depuración/desarrollo" de QGIS) para ver el pedido HTTP REAL que termina
    saliendo - incluyendo si lleva header Authorization - sin depender de que nuestro propio codigo
    lo haya logueado bien. Nunca loguea el valor del token, solo si esta presente o no. Diagnostico
    temporal (29/12/2026) para el bug "no se pudo encontrar el typename en las capacidades" que
    afecta a cualquier usuario via OIDC - ver docs/plan-oidc-bearer-geoserver.md."""

    def __init__(self):
        self._nam = QgsNetworkAccessManager.instance()
        self._nam.requestAboutToBeCreated.connect(self._onRequest)
        self._nam.finished.connect(self._onFinished)

    def _onRequest(self, operation, request, data=None):
        try:
            tieneAuth = request.hasRawHeader(b"Authorization")
            logger.info(
                f"[diag-net] -> op={operation} url={request.url().toString()} "
                f"Authorization={'SI' if tieneAuth else 'NO'}")
        except Exception as e:
            logger.info(f"[diag-net] error leyendo request: {type(e).__name__}: {e}")

    def _onFinished(self, reply):
        try:
            status = reply.attribute(QNetworkRequest.HttpStatusCodeAttribute)
            logger.info(
                f"[diag-net] <- status={status} url={reply.request().url().toString()}")
        except Exception as e:
            logger.info(f"[diag-net] error leyendo reply: {type(e).__name__}: {e}")

    def desconectar(self):
        try:
            self._nam.requestAboutToBeCreated.disconnect(self._onRequest)
            self._nam.finished.disconnect(self._onFinished)
        except Exception:
            pass


class CargaCapasProyecto :

    def __cargarCapasWorkspace(self, aplicacion, userLogin, passLogin, sobreEscribirCapas):
        retorno = ""

        urlGeoserver = ConfigProperties.getPropery("Geoserver", "urlApi")
        urlWFS = ConfigProperties.getPropery("Geoserver", "urlComplementoWFS")

        #INVOCO LA API DE GEOSERVER PARA TRAERME LAS CAPAS DE UN WORKSPACE DETERMINADO
        layers = GeoserverApi.getLayersFromWorkspace(aplicacion, urlGeoserver, userLogin, passLogin)
        if layers is not None:
            # En modo OIDC la QgsAuthMethodConfig (tipo OAuth2) ya se creo una sola vez al hacer
            # login (ver IM_layer_loader.iniciarSesionOidc) - no hay "una por username" como en
            # LDAP, asi que no hay nada que (re)guardar aca.
            if not isinstance(passLogin, CredencialOidc):
                FuncionesAutenticacion.cargarAutenticacionBasic(userLogin, passLogin)
            vieneMetadataWorkspace = False
            try:
                if len(layers['layers']['layer']) > 0:
                    vieneMetadataWorkspace = True
            except:
                vieneMetadataWorkspace = False
            if vieneMetadataWorkspace:
                cargoAlgunaCapa=False

                if isinstance(passLogin, CredencialOidc):
                    # Calentar el token ANTES de tocar el proveedor WFS nativo: QgsBlockingNetworkRequest
                    # (via _requestBearer, mismo mecanismo que ya usamos para getLayersFromWorkspace/
                    # atributocapaformat) bloquea de verdad hasta que el handshake OAuth2 completo
                    # (incluido un refresh si hace falta) termine - no es un reintento a ciegas, es
                    # forzar que el cache de QgsAuthManager tenga un token valido antes de que el
                    # proveedor WFS (que lo resuelve en su propio hilo) lo necesite. Confirmado en vivo
                    # 2026-12-29: sin esto, los primeros intentos tras un login fallan con "no se pudo
                    # encontrar el typename en las capacidades" sin ni siquiera llegar a pedir nada por
                    # red - ver docs/plan-oidc-bearer-geoserver.md.
                    FuncionesAutenticacion.logEstadoAuthcfg("antes del calentamiento en cargaCapasProyecto")
                    inicioCalentamiento = time.perf_counter()
                    ServiciosRest._requestBearer(
                        urlGeoserver + "/wfs?service=WFS&request=GetCapabilities",
                        passLogin.authcfg, "application/xml")
                    logger.info(
                        f"[diag-tiempo] calentamiento de token tardo "
                        f"{time.perf_counter() - inicioCalentamiento:.2f}s")

                #ACA AGREGAMOS LA PARTE PARA ARMAR EL GRUPO POR WS
                root = QgsProject.instance().layerTreeRoot()
                if not FuncionesMapa.existeGrupo(aplicacion):
                    grupoCapasBase = root.addGroup(aplicacion) 
                    grupoCapasBase.setIsMutuallyExclusive(False)
                else:
                    grupoCapasBase = root.findGroup(aplicacion)
                grupoCapasBase.setExpanded(False)
                #FIN DE LOGICA PARA GRUPO
                
                for layer in layers['layers']['layer']:
                    nombreCapa = layer['name']
                    capa = aplicacion+":"+nombreCapa

                    atributosCapa = ServiciosCapas.obtenerAtributosCapa(userLogin, nombreCapa, aplicacion)
                    esWFS=True

                    # CRS por capa (plan de soporte multi-CRS): el backend informa el epsg real de
                    # cada capa/workspace en "datos.epsg" (ver ConfigParser/DatosCapa). Si por algun
                    # motivo no vino (capa vieja sin recompilar, backend caido), se cae al default de
                    # instalacion en metadata.txt - nunca se asume 32721 a fuego.
                    epsgCapa = ConfigProperties.getEPSG()
                    if atributosCapa is not None:
                        tipo = atributosCapa["datos"]["tipo"]
                        if tipo is not None and tipo.upper() == "WMS":
                            esWFS=False
                        epsgCapa = atributosCapa["datos"].get("epsg") or epsgCapa

                    if esWFS:
                        # NOTA (5/9/2026): se probo "InvertAxisOrientation" acá para corregir un bug
                        # de orden de ejes en capas EPSG:4326 (WFS-T Insert declaraba
                        # srsName="urn:ogc:def:crs:EPSG::4326" - lat,lon segun spec de GeoServer -
                        # pero mandaba las coordenadas sin invertir). SE REVIRTIO: el mismo flag
                        # tambien afecta la LECTURA (GetFeature) via el parser GML de QGIS
                        # (qgsgml.cpp), y como las respuestas de lectura de este servidor usan un
                        # srsName distinto (forma "http://.../epsg.xml#4326", no URN), forzar el
                        # flag hacia terminaba invirtiendo datos de lectura que ya estaban bien -
                        # confirmado comparando esta capa cargada por el plugin vs. agregada nativa
                        # por QGIS (WFS/OGC API) contra el mismo servidor: la nativa se ve correcta,
                        # esta con el flag no.
                        #
                        # FIX REAL (5/9/2026): bug conocido y confirmado por QGIS mismo -
                        # https://github.com/qgis/QGIS/issues/57965 ("WFS-T 1.0 transactions to
                        # GeoServer have incorrect axis order when QGIS set to WFS 2.0 mode").//
                        # Con conexion WFS 2.0 (la que usa por defecto si no se fuerza version),
                        # QGIS cae a WFS-T 1.0 para las transacciones de escritura, que tiene
                        # reglas de eje distintas a WFS 1.1/2.0 - "las opciones de invertir eje no
                        # tienen ningun efecto en transacciones WFS-T 1.0 enviadas en modo WFS 2.0"
                        # (cita del propio reporte). El workaround oficial de QGIS: forzar version
                        # 1.1 en la conexion. "version" tiene que ir como parametro de nivel
                        # superior del QgsDataSourceUri (no embebido en el string de "url" - el
                        # proveedor WFS descarta ese valor sin leerlo, mismo problema que tuvo
                        # "srsname" antes).
                        wfs_url = urlGeoserver+urlWFS+"&srsname=EPSG:"+epsgCapa
                        dsu = QgsDataSourceUri()
                        dsu.setParam( 'url', wfs_url)
                        dsu.setParam( 'typename', capa)
                        dsu.setParam( 'version', '1.1.0')
                        # En modo OIDC "passLogin" es una CredencialOidc (no hay password real) -
                        # la capa se autentica con la QgsAuthMethodConfig tipo OAuth2 ya creada,
                        # nunca con "userLogin" (que paso a ser el preferred_username, no un id de
                        # config de autenticacion).
                        if isinstance(passLogin, CredencialOidc):
                            authcfgUsado = passLogin.authcfg
                        else:
                            authcfgUsado = userLogin
                        dsu.setAuthConfigId(authcfgUsado)
                        logger.info(
                            f"[diag-carga-capas] PRE creando capa WFS '{capa}' - usuario={userLogin} "
                            f"authcfg={authcfgUsado} wfs_url={wfs_url}")
                        if isinstance(passLogin, CredencialOidc):
                            FuncionesAutenticacion.logEstadoAuthcfg(f"justo antes de QgsVectorLayer '{capa}'")
                        # creo la capa
                        layerToLoad = QgsVectorLayer(dsu.uri(), capa, "WFS")
                        if not layerToLoad.isValid():
                            dp = layerToLoad.dataProvider()
                            logger.info(
                                f"[diag-carga-capas] POST capa WFS '{capa}' - isValid=False "
                                f"error_layer='{layerToLoad.error().message()}' "
                                f"error_provider='{dp.error().message() if dp else 'sin provider'}' "
                                f"provider_valid={dp.isValid() if dp else 'N/A'}")
                        else:
                            logger.info(f"[diag-carga-capas] POST capa WFS '{capa}' - isValid=True")
                    else:
                        uri_config = {
                            "crs": "EPSG:"+epsgCapa,
                            "format": "image/png",
                            "layers": capa,
                            "url": urlGeoserver+"/wms",
                            "styles": None,
                        }
                        uri = QgsDataSourceUri()
                        for key, val in uri_config.items():
                            uri.setParam(key, val)
                        if isinstance(passLogin, CredencialOidc):
                            authcfgUsado = passLogin.authcfg
                        else:
                            authcfgUsado = userLogin
                        uri.setAuthConfigId(authcfgUsado)

                        logger.info(
                            f"[diag-carga-capas] PRE creando capa WMS '{capa}' - usuario={userLogin} "
                            f"authcfg={authcfgUsado}")
                        layerToLoad = QgsRasterLayer(str(uri.encodedUri(), "utf-8"), capa, "wms")
                        logger.info(
                            f"[diag-carga-capas] POST capa WMS '{capa}' - isValid={layerToLoad.isValid()} "
                            f"error={layerToLoad.error().message() if not layerToLoad.isValid() else ''}")
                        
                    # si la capa es valida la cargo
                    if layerToLoad.isValid():
                        if isinstance(passLogin, CredencialOidc):
                            FuncionesAutenticacion.logEstadoAuthcfg(f"EXITO cargando capa '{capa}'")
                        if sobreEscribirCapas:
                            FuncionesMapa.eliminaCapaProyecto(capa)
                        if not FuncionesMapa.existeCapaProyecto(capa):
                            FuncionesMapa.agregarCapaProyectoAGrupo(layerToLoad, grupoCapasBase)
                            FuncionesMapa.setExpandedCapaProyecto(capa, False)

                            try:
                                visible = atributosCapa["visible"]
                            except:
                                visible = False
                            FuncionesMapa.setVisibleCapaProyecto(capa, visible)
                            #UNA VEZ AGREGADA LA CAPA, LE CARGO EL ESTILO DEFINIDO EN GEOSERVER
                            if esWFS:
                                FuncionesMapa.cargarEstiloCapa(aplicacion, nombreCapa, urlGeoserver, userLogin, passLogin)
                            #ACA LLAMARIA AL MODULO DE LAS APLICACIONES
                            Aplicaciones.procesarCapasAplicacion(aplicacion, capa)

                            if atributosCapa is not None and "pk" in atributosCapa:
                                FuncionesExportacion.cargarOpcionExportarCSV(aplicacion, capa, userLogin, atributosCapa)

                        cargoAlgunaCapa = True

                    # si la capa no es valida para el usuario anoto el mensaje
                    else:
                        if isinstance(passLogin, CredencialOidc):
                            FuncionesAutenticacion.logEstadoAuthcfg(f"FALLO cargando capa '{capa}'")
                        retorno += "\n"+"El usuario " + userLogin + " no puede cargar la capa " + capa
                # si cargue alguna capa, borro el mensaje que venia guardando para no interrumpir el proceso
                if cargoAlgunaCapa:
                    Aplicaciones.procesarAplicacion(aplicacion)
                    retorno = ""
            else:
                retorno += "\n" + "No se pudo recuperar las capas del workspace " + aplicacion
        else:
            retorno += "\n" + "No se pudo recuperar las capas del workspace " + aplicacion
        return retorno



    def __cargarCapasBase(self, cargaCapaBaseDict):
        # cargaCapaBaseDict: capa -> (seccion, seCarga) - ver ConfigProperties.getCapasBaseParaWorkspaces
        FuncionesMapa.eliminarCapasBase(cargaCapaBaseDict)
        for capa, (seccion, seCarga) in cargaCapaBaseDict.items():
            if seCarga:
                root = QgsProject.instance().layerTreeRoot()
                if not FuncionesMapa.existeGrupo("Mapas base"):
                    grupoCapasBase = root.addGroup("Mapas base")
                    grupoCapasBase.setIsMutuallyExclusive(True)
                else:
                    grupoCapasBase = root.findGroup("Mapas base")
                FuncionesMapa.agregarCapasBase(seccion, capa, grupoCapasBase)
        #PRENDO UNA DE LAS CAPAS ACTIVAS SI ES QUE HAY
        FuncionesMapa.activoCapaBase(cargaCapaBaseDict)

    @staticmethod
    def cargaCapasProyecto(workSpacesSelected, userLogin, passLogin, cargaCapaBaseDict, sobreEscribirCapas):
        retorno=""
        cargaCapas = CargaCapasProyecto()
        diagNet = _DiagNetworkLogger()
        try:
            for item in workSpacesSelected:
                workspace = item.text().lower()
                retorno += cargaCapas.__cargarCapasWorkspace(workspace, userLogin, passLogin, sobreEscribirCapas)
        finally:
            diagNet.desconectar()

        cargaCapas.__cargarCapasBase(cargaCapaBaseDict)
        return retorno
