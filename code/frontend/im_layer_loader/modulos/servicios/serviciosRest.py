import requests
from PyQt5.QtWidgets import QMessageBox
from requests.auth import HTTPBasicAuth
import json
from PyQt5.QtWidgets import QMessageBox
from qgis.core import QgsBlockingNetworkRequest
from qgis.PyQt.QtCore import QUrl
from qgis.PyQt.QtNetwork import QNetworkRequest
from ..utilidades.logger import SafePluginLogger

logger = SafePluginLogger.init_logger()


class CredencialOidc:
	"""Reemplaza a la password de LDAP cuando el modo de login activo es OIDC - en vez de una
	contrasena real, envuelve el id de la QgsAuthMethodConfig tipo OAuth2 ya creada (ver
	FuncionesAutenticacion.cargarAutenticacionOAuth2). Los metodos "...Auth..." de ServiciosRest
	revisan si "password" es una instancia de esta clase para usar Bearer en vez de Basic - asi
	ninguna de las funciones intermedias (GeoserverApi, ServiciosCapas, FuncionesMapa, ...)
	necesita saber que modo de login esta activo, solo siguen pasando (usuario, password) como
	siempre."""
	def __init__(self, authcfg):
		self.authcfg = authcfg


class ServiciosRest :

	@staticmethod
	def _requestBearer(urlServicio, authcfg, accept, metodo="GET", body=None):
		"""Pedido autenticado via la QgsAuthMethodConfig indicada (tipicamente tipo OAuth2) usando
		el motor de red propio de QGIS - es el unico que entiende esa config (la libreria
		"requests" no tiene forma de usarla). Sincrono (QgsBlockingNetworkRequest): si hace falta
		el login interactivo (navegador), QGIS lo maneja solo y esta llamada espera a que termine.
		Devuelve el QgsNetworkReplyContent, o None si fallo."""
		request = QNetworkRequest(QUrl(urlServicio))
		request.setRawHeader(b"Accept", accept.encode("utf-8"))
		blocking = QgsBlockingNetworkRequest()
		blocking.setAuthCfg(authcfg)
		if metodo == "POST":
			request.setHeader(QNetworkRequest.ContentTypeHeader, "application/json")
			err = blocking.post(request, body if body is not None else b"")
		else:
			err = blocking.get(request)
		if err != QgsBlockingNetworkRequest.ErrorCode.NoError:
			logger.error(
				f'Error en pedido Bearer (authcfg={authcfg}): {blocking.errorMessage()}. '
				f'url: {urlServicio}')
			return None
		return blocking.reply()

	@staticmethod
	def invocarRestGetBearer(urlServicio, authcfg):
		try:
			reply = ServiciosRest._requestBearer(urlServicio, authcfg, 'application/json')
			if reply is None:
				return None
			return json.loads(bytes(reply.content()).decode('utf-8'))
		except Exception as error:
			logger.error(f'Error en la red. En "invocarRestGetBearer" en ServiciosRest: {type(error).__name__} : {error}. urlServicio: {urlServicio}')
			return None

	@staticmethod
	def invocarRestGetAuthSldBearer(urlServicio, authcfg):
		try:
			reply = ServiciosRest._requestBearer(urlServicio, authcfg, 'application/vnd.ogc.sld+xml')
			if reply is None:
				return None
			return bytes(reply.content())
		except Exception as error:
			logger.error(f'Error en la red. En "invocarRestGetAuthSldBearer" en ServiciosRest: {type(error).__name__} : {error}. urlServicio: {urlServicio}')
			return None

	@staticmethod
	def invocarRestPostAuthBearer(urlServicio, data, authcfg):
		try:
			body = json.dumps(data).encode('utf-8')
			reply = ServiciosRest._requestBearer(urlServicio, authcfg, 'application/json', metodo="POST", body=body)
			if reply is None:
				return None
			return json.loads(bytes(reply.content()).decode('utf-8'))
		except Exception as error:
			logger.error(f'Error en la red. En "invocarRestPostAuthBearer" en ServiciosRest: {type(error).__name__} : {error}. urlServicio: {urlServicio}')
			return None

	@staticmethod
	def invocarRestGet(urlServicio):

		try:
			headers = {'Accept': 'application/json'}
			response = None  # Inicializamos la variable para usarla más adelante
			with requests.get(urlServicio, headers=headers) as response:
				response.raise_for_status()  # Lanza excepción para códigos de error HTTP (4xx y 5xx)
				return response.json()  # Devuelve el JSON parseado si ok
		except requests.exceptions.HTTPError as error:
			# Manejo de errores HTTP específicos
			if response is not None and response.status_code == 404:
				logger.error(
					f'Error 404: No se encuentra la metadata. '
					f'status_code: {response.status_code}, response.text: {response.text}, '
					f'reason: {response.reason}, url: {urlServicio}')
			else:
				logger.error(
					f'Error HTTP en el request. Tipo: {type(error).__name__}, Detalle: {error}, '
					f'url: {urlServicio}, response: {response.text if response else "N/A"}')
			return None
		except requests.exceptions.RequestException as error:
			# Manejo de errores de conexión, timeout u otros relacionados con requests
			logger.error(
				f'Error en la solicitud. Tipo: {type(error).__name__}, Detalle: {error}, url: {urlServicio}')
			return None
		except json.JSONDecodeError as error:
			# Manejo de errores al parsear JSON
			logger.error(
				f"Error al parsear JSON: {error}. URL: {urlServicio}, "
				f"Respuesta: {response.text if response else 'N/A'}")
			return None
		except Exception as error:
			# Manejo de errores inesperados
			logger.error(
				f"Error inesperado. Tipo: {type(error).__name__}, Detalle: {error}, url: {urlServicio}")
			return None

	@staticmethod
	def invocarRestGetAuth(urlServicio, usuario, password):
		if isinstance(password, CredencialOidc):
			return ServiciosRest.invocarRestGetBearer(urlServicio, password.authcfg)
		try:
			headers = {'Accept': 'application/json'}
			auth=HTTPBasicAuth(usuario, password)
			response = requests.get(urlServicio, headers=headers, auth=auth)
			return response.json()
		except Exception as error:
			logger.error(f'Error en la red. En "invocarRestGetAuth" en ServiciosRest: {type(error).__name__} : {error}. urlServicio: {urlServicio}')
			return None

	@staticmethod
	def invocarRestGetAuthSld(urlServicio, usuario, password):
		if isinstance(password, CredencialOidc):
			return ServiciosRest.invocarRestGetAuthSldBearer(urlServicio, password.authcfg)
		try:
			headers = {'Accept': 'application/vnd.ogc.sld+xml'}
			auth=HTTPBasicAuth(usuario, password)
			response = requests.get(urlServicio, headers=headers, auth=auth)
			return response.content
		except Exception as error:
			logger.error(f'Error en la red. En "invocarRestGetAuthSld" en ServiciosRest: {type(error).__name__} : {error}. urlServicio: {urlServicio}')
			return None

	@staticmethod
	def invocarRestPost(urlServicio, data):
		try:
			headers = {'Accept': 'application/json'}
			response = requests.post(urlServicio, json=data, headers=headers)
			return response.json()
		except Exception as error:
			logger.error(f'Error en la red. En "invocarRestPost" en ServiciosRest: {type(error).__name__} : {error}. urlServicio: {urlServicio}')
			return None

	@staticmethod
	def invocarRestPostAuth(urlServicio, data, usuario, password):
		if isinstance(password, CredencialOidc):
			return ServiciosRest.invocarRestPostAuthBearer(urlServicio, data, password.authcfg)
		try:
			headers = {'Accept': 'application/json'}
			auth = HTTPBasicAuth(usuario, password)
			response = requests.post(urlServicio, json=data, headers=headers, auth=auth)
			return response.json()
		except Exception as error:
			logger.error(f'Error en la red. En "invocarRestPostAuth" en ServiciosRest: {type(error).__name__} : {error}. urlServicio: {urlServicio}')
			return None

	@staticmethod
	def invocarRestPostCSV(urlServicio, data):
		try:
			headers = {'Accept': 'text/csv'}
			response = requests.post(urlServicio, json=data, stream=True, headers=headers)
			return response
		except Exception as error:
			logger.error(f'Error en la red. En "invocarRestPostCSV" en ServiciosRest: {type(error).__name__} : {error}. urlServicio: {urlServicio}')
			return None