#!/bin/bash
# Pre-descarga los modulos COMMUNITY_EXTENSIONS de GeoServer con el nombre de archivo que
# install-extensions.sh (el script de la imagen oficial docker.osgeo.org/geoserver) espera
# encontrar ya en /opt/additional_libs, montado desde server/geoserver/community-plugins-cache/.
#
# Por que hace falta: el install-extensions.sh de la imagen 2.28.0 no tiene fallback de nombre -
# busca literalmente "geoserver-${GEOSERVER_VERSION}-${EXTENSION}-plugin.zip" (ej.
# geoserver-2.28.0-sec-oidc-plugin.zip), pero los modulos community se publican en build nightly
# con el sufijo de version real de esa rama, no la version de release (ej.
# geoserver-2.28-SNAPSHOT-sec-oidc-plugin.zip para la rama 2.28.x). Sin este script,
# COMMUNITY_EXTENSIONS falla en silencio con "URL does not exist" y el modulo nunca se instala.
#
# Uso (antes de 'docker compose up', cada vez que cambie COMMUNITY_EXTENSIONS en .env):
#   ./docker/fetch-community-extensions.sh
#
# Idempotente: si el zip ya existe en el cache, no vuelve a descargarlo.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${PROJECT_ROOT}/.env"
CACHE_DIR="${PROJECT_ROOT}/server/geoserver/community-plugins-cache"

if [[ -f "${ENV_FILE}" ]]; then
  # Igual que docker compose: una variable ya exportada en el shell (ej. para testear
  # puntualmente) gana por sobre el valor de .env, no al reves.
  while IFS='=' read -r key value; do
    [[ -z "${key}" || "${key}" == \#* ]] && continue
    if [[ -z "${!key+x}" ]]; then
      export "${key}=${value}"
    fi
  done < <(grep -v '^\s*#' "${ENV_FILE}" | grep '=')
fi

GS_VERSION="${GS_VERSION:-2.28.0}"
COMMUNITY_EXTENSIONS="${COMMUNITY_EXTENSIONS:-}"
COMMUNITY_PLUGIN_URL="${COMMUNITY_PLUGIN_URL:-https://build.geoserver.org/geoserver/2.28.x/community-latest}"

if [[ -z "${COMMUNITY_EXTENSIONS}" ]]; then
  echo "COMMUNITY_EXTENSIONS esta vacio en .env - nada para descargar."
  exit 0
fi

mkdir -p "${CACHE_DIR}"

# Los builds nightly de modulos community usan "<branch_minor>-SNAPSHOT" (ej. 2.28-SNAPSHOT),
# no el GS_VERSION de release completo (2.28.0). Se puede sobreescribir con
# COMMUNITY_FILENAME_VERSION si algun dia cambia la convencion de build.geoserver.org.
DEFAULT_COMMUNITY_FILENAME_VERSION="$(echo "${GS_VERSION}" | sed -E 's/^([0-9]+\.[0-9]+)\..*/\1-SNAPSHOT/')"
COMMUNITY_FILENAME_VERSION="${COMMUNITY_FILENAME_VERSION:-${DEFAULT_COMMUNITY_FILENAME_VERSION}}"

IFS=',' read -ra MODULES <<< "${COMMUNITY_EXTENSIONS}"
for module in "${MODULES[@]}"; do
  module="$(echo "${module}" | xargs)"
  [[ -z "${module}" ]] && continue

  real_name="geoserver-${COMMUNITY_FILENAME_VERSION}-${module}-plugin.zip"
  expected_name="geoserver-${GS_VERSION}-${module}-plugin.zip"
  dest="${CACHE_DIR}/${expected_name}"
  url="${COMMUNITY_PLUGIN_URL}/${real_name}"

  if [[ -f "${dest}" ]]; then
    echo "[fetch-community-extensions] ${expected_name} ya esta en cache, no se vuelve a descargar."
    continue
  fi

  echo "[fetch-community-extensions] Descargando ${module} desde ${url}"
  if ! curl -fsSL "${url}" -o "${dest}.tmp"; then
    echo "[fetch-community-extensions] ERROR: no se encontro ${url}"
    echo "  Verificar manualmente en ${COMMUNITY_PLUGIN_URL}/ el nombre real del zip para '${module}'"
    rm -f "${dest}.tmp"
    exit 1
  fi
  mv "${dest}.tmp" "${dest}"
  echo "[fetch-community-extensions] Guardado como ${dest} (renombrado para que install-extensions.sh lo reconozca)"
done
