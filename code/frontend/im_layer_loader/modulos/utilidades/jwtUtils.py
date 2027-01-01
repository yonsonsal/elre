import base64
import json


def extraerSid(token):
    """Decodifica el payload de un JWT (sin verificar firma - no hace falta, es solo diagnostico,
    nunca una decision de seguridad) y devuelve el claim "sid" (session id de Keycloak - identifica
    a que sesion pertenece ese token puntual). None si el token es invalido o no tiene ese claim.

    Agregado 01/01/2027 para instrumentar la intermitencia de login/logout SSO (ver
    docs/investigacion-pkce-authcode-flow-qgis.md, seccion 5): permite confirmar si un intento que
    falla y uno que despues funciona usan la MISMA sesion de Keycloak o una distinta - algo que
    hoy no se puede saber solo con los logs existentes."""
    if not token:
        return None
    try:
        partes = token.split(".")
        if len(partes) != 3:
            return None
        payload = partes[1]
        payload += "=" * (-len(payload) % 4)
        data = json.loads(base64.urlsafe_b64decode(payload).decode("utf-8"))
        return data.get("sid")
    except Exception:
        return None
