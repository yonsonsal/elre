#!/bin/bash
# Genera security/filter/{oidc-login,oidc-bearer}/config.xml a partir de sus .template,
# sustituyendo las variables OIDC_* definidas en .env.
#
# Por que hace falta: GeoServer NO sustituye ${VAR} en el config.xml de estos filtros de seguridad
# (confirmado en vivo 2026-12-12 - Spring Security recibe el texto literal "${VAR}" y explota con
# "Not enough variable values available to expand 'VAR'", tratando el "{VAR}" como su propia
# sintaxis de template de redirect-uri). El mecanismo ${VAR} SI funciona para otras cosas
# (parametros de datastore, por ejemplo), pero no para estos filtros - no asumir que es generico.
#
# Uso (antes de 'docker compose up', cada vez que cambie algun OIDC_* en .env):
#   ./docker/render-oidc-filter-config.sh
#
# Idempotente: se puede correr las veces que haga falta, siempre sobreescribe el config.xml desde
# el .template (nunca al reves - no editar el config.xml generado a mano, se pierde en el proximo
# render).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${PROJECT_ROOT}/.env"
FILTER_DIR="${PROJECT_ROOT}/server/geoserver/data_dir/security/filter"

if [[ -f "${ENV_FILE}" ]]; then
  # Igual que fetch-community-extensions.sh: una variable ya exportada en el shell gana por sobre
  # el valor de .env, no al reves.
  while IFS='=' read -r key value; do
    [[ -z "${key}" || "${key}" == \#* ]] && continue
    if [[ -z "${!key+x}" ]]; then
      export "${key}=${value}"
    fi
  done < <(grep -v '^\s*#' "${ENV_FILE}" | grep '=')
fi

VARS=(
  OIDC_CLIENT_ID
  OIDC_CLIENT_SECRET
  OIDC_USERNAME_ATTRIBUTE
  OIDC_BASE_REDIRECT_URI
  OIDC_REDIRECT_URI
  OIDC_DISCOVERY_URI
  OIDC_AUTHORIZATION_URI
  OIDC_TOKEN_URI
  OIDC_USERINFO_URI
  OIDC_JWKS_URI
  OIDC_LOGOUT_URI
  OIDC_ISSUER
)

for v in "${VARS[@]}"; do
  if [[ -z "${!v:-}" ]]; then
    echo "[render-oidc-filter-config] ERROR: ${v} no esta definida (revisar .env)" >&2
    exit 1
  fi
done

render_one() {
  local name="$1"
  local template="${FILTER_DIR}/${name}/config.xml.template"
  local output="${FILTER_DIR}/${name}/config.xml"

  if [[ ! -f "${template}" ]]; then
    echo "[render-oidc-filter-config] ERROR: no existe ${template}" >&2
    exit 1
  fi

  local content
  content="$(cat "${template}")"
  for v in "${VARS[@]}"; do
    local value="${!v}"
    # Escapar & y el separador de sed en el valor, por si alguna URL lo trae.
    local escaped="${value//\\/\\\\}"
    escaped="${escaped//&/\\&}"
    content="$(printf '%s' "${content}" | sed "s|\${${v}}|${escaped}|g")"
  done

  printf '%s' "${content}" > "${output}"
  echo "[render-oidc-filter-config] Generado ${output}"
}

render_one "oidc-login"
render_one "oidc-bearer"
