#!/bin/bash
# Pone en vigencia el perfil de autenticación elegido en COMPOSE_PROFILES (.env): copia el
# security/config.xml correcto (role service activo + filtros del chain "web") desde
# server/geoserver/auth-profiles/<perfil>/security-config.xml hacia el data_dir real.
#
# No borra ni inventa configuración - los role services y filtros de AMBOS perfiles siguen
# definidos siempre en el data_dir (ldap-roles, jdbc_role_service, form, oidc-login); este script
# solo decide cuáles quedan "enchufados" en <roleServiceName> y en el chain "web", para que nunca
# haya más de un provider activo a la vez.
#
# Uso (antes de 'docker compose up', cada vez que cambie COMPOSE_PROFILES en .env):
#   ./docker/select-auth-profile.sh
#
# Ver README-perfiles.md en este mismo directorio para la explicación completa de los perfiles.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${PROJECT_ROOT}/.env"
PROFILES_DIR="${PROJECT_ROOT}/server/geoserver/auth-profiles"
OUTPUT="${PROJECT_ROOT}/server/geoserver/data_dir/security/config.xml"

if [[ -f "${ENV_FILE}" ]]; then
  while IFS='=' read -r key value; do
    [[ -z "${key}" || "${key}" == \#* ]] && continue
    if [[ -z "${!key+x}" ]]; then
      export "${key}=${value}"
    fi
  done < <(grep -v '^\s*#' "${ENV_FILE}" | grep '=')
fi

PROFILE="${COMPOSE_PROFILES:-}"

if [[ -z "${PROFILE}" ]]; then
  echo "[select-auth-profile] ERROR: COMPOSE_PROFILES no esta definida en .env (valores validos: ldap, oidc)" >&2
  exit 1
fi

SOURCE="${PROFILES_DIR}/${PROFILE}/security-config.xml"
if [[ ! -f "${SOURCE}" ]]; then
  echo "[select-auth-profile] ERROR: no existe un perfil '${PROFILE}' (buscado en ${SOURCE})" >&2
  echo "  Perfiles disponibles: $(ls "${PROFILES_DIR}")" >&2
  exit 1
fi

cp "${SOURCE}" "${OUTPUT}"
echo "[select-auth-profile] Perfil '${PROFILE}': copiado ${SOURCE} -> ${OUTPUT}"

if [[ "${PROFILE}" == "oidc" ]]; then
  echo "[select-auth-profile] Perfil con login OIDC - generando tambien el filtro oidc-login..."
  "${SCRIPT_DIR}/render-oidc-filter-config.sh"
fi
