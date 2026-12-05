#!/bin/bash
# Genera un truststore de Java PROPIO (no toca el cacerts por defecto de la imagen) con el
# certificado del IdP (AD FS u otro) ya importado, para que GeoServer confie en el al llamar su
# discovery endpoint/tokens por HTTPS.
#
# Por que un truststore propio y no 'keytool -importcert' sobre el cacerts de la imagen: el
# cacerts default se pierde cada vez que se actualiza la imagen base. Un archivo propio,
# versionado por script (no a mano), sobrevive a eso. Y el mismo mecanismo (dos flags de JVM) es
# portable 1:1 a la instalacion nativa en Windows Server del cliente real - solo cambia DONDE se
# setean esos flags (aca via EXTRA_JAVA_OPTS, en Windows como parametro del servicio Tomcat).
#
# Entrada esperada: server/geoserver/certs/idp-cert.cer (el certificado que entregue el equipo de
# IT que administra el AD FS/IdP real - en el laboratorio, el autofirmado de AD FS exportado con
# Get-AdfsCertificate). No versionado (es especifico de cada ambiente/cliente).
#
# Salida: server/geoserver/certs/idp-truststore.jks (tampoco versionado - se regenera con este
# script, no hace falta commitearlo).
#
# Uso:
#   ./docker/build-idp-truststore.sh
#   ./docker/build-idp-truststore.sh /ruta/a/otro-cert.cer   # override del cert de entrada
#
# Usa el keytool DE LA MISMA IMAGEN de GeoServer (no el del Mac/Linux local) para evitar cualquier
# incompatibilidad de formato de keystore entre versiones de JDK.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CERTS_DIR="${PROJECT_ROOT}/server/geoserver/certs"
ENV_FILE="${PROJECT_ROOT}/.env"

if [[ -f "${ENV_FILE}" ]]; then
  while IFS='=' read -r key value; do
    [[ -z "${key}" || "${key}" == \#* ]] && continue
    if [[ -z "${!key+x}" ]]; then
      export "${key}=${value}"
    fi
  done < <(grep -v '^\s*#' "${ENV_FILE}" | grep '=')
fi

GEOSERVER_IMAGE="${GEOSERVER_IMAGE:-docker.osgeo.org/geoserver:2.28.0}"
CERT_FILE="${1:-${CERTS_DIR}/idp-cert.cer}"
TRUSTSTORE_FILE="${CERTS_DIR}/idp-truststore.jks"
TRUSTSTORE_PASSWORD="${IDP_TRUSTSTORE_PASSWORD:-changeit}"
ALIAS="idp-oidc-cert"

if [[ ! -f "${CERT_FILE}" ]]; then
  echo "ERROR: no se encontro ${CERT_FILE}"
  echo "  Pone ahi el certificado del IdP (.cer/.crt) - en el laboratorio, el que exporta"
  echo "  Get-AdfsCertificate; en el cliente real, el que entregue su equipo de IT."
  exit 1
fi

mkdir -p "${CERTS_DIR}"
rm -f "${CERTS_DIR}/idp-truststore.jks.new"

echo "[build-idp-truststore] Generando truststore propio con ${CERT_FILE} (alias '${ALIAS}')..."
docker run --rm \
  --entrypoint keytool \
  -v "${CERTS_DIR}:/work" \
  "${GEOSERVER_IMAGE}" \
  -importcert -noprompt \
  -alias "${ALIAS}" \
  -file "/work/$(basename "${CERT_FILE}")" \
  -keystore "/work/idp-truststore.jks.new" \
  -storepass "${TRUSTSTORE_PASSWORD}"

mv "${CERTS_DIR}/idp-truststore.jks.new" "${TRUSTSTORE_FILE}"

echo "[build-idp-truststore] Listo: ${TRUSTSTORE_FILE}"
echo ""
echo "Para que GeoServer lo use, agregar a EXTRA_JAVA_OPTS en .env (o confirmar que ya este):"
echo "  -Djavax.net.ssl.trustStore=/opt/idp-certs/idp-truststore.jks -Djavax.net.ssl.trustStorePassword=${TRUSTSTORE_PASSWORD}"
echo "y recrear el contenedor: docker compose up -d geoserver"
