#!/usr/bin/env bash
set -Eeuo pipefail


# =============================================================================
# HAIDAL VM2 Core Startup
#
# Purpose:
#   Starts the long-running VM2 services:
#     - OMOP CDM PostgreSQL
#     - OHDSI WebAPI
#     - OHDSI ATLAS
#     - Internal Traefik router
#     - HTTPS nginx reverse proxy
#
# Behavior:
#   1. Validates the real VM2 environment file and Compose model.
#   2. Rejects unresolved CHANGE_ME deployment placeholders.
#   3. Checks that the configured TLS certificate and key exist.
#   4. Starts the VM2 Compose deployment.
#   5. Waits until WebAPI and ATLAS respond through HTTPS.
#
# The local readiness probe bypasses certificate verification only to determine
# application availability. Certificate trust must be validated separately
# during deployment acceptance.
#
# This script does not run Achilles automatically.
#
# Usage:
#   ./HAIDAL-stack/scripts/up-vm2.sh
#
# Optional overrides:
#   VM2_ENV_FILE=/path/to/vm2.env ./HAIDAL-stack/scripts/up-vm2.sh
#   VM2_READY_TIMEOUT_SECONDS=1200 ./HAIDAL-stack/scripts/up-vm2.sh
#
# The script can be executed from any working directory.
# =============================================================================

SCRIPT_DIR="$(
  cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &&
  pwd
)"

HAIDAL_ROOT="$(
  cd -- "${SCRIPT_DIR}/.." &&
  pwd
)"

SETUP_DIR="${HAIDAL_ROOT}/setup"

ENV_FILE="${VM2_ENV_FILE:-${SETUP_DIR}/env/vm2.env}"
COMPOSE_FILE="${SETUP_DIR}/compose.vm2.yaml"
READY_TIMEOUT_SECONDS="${VM2_READY_TIMEOUT_SECONDS:-900}"

COMPOSE=(
  docker compose
  --env-file "${ENV_FILE}"
  -f "${COMPOSE_FILE}"
)

die() {
  echo "ERROR: $*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 ||
    die "Required command not found: $1"
}

show_failure_details() {
  echo
  echo "=== VM2 container status ==="
  "${COMPOSE[@]}" ps --all || true

  echo
  echo "=== Recent VM2 logs ==="
  "${COMPOSE[@]}" logs \
    --tail 100 \
    haidal-cdm \
    webapi-source-init \
    ohdsi-webapi \
    ohdsi-atlas \
    traefik \
    haidal-nginx \
    || true
}

get_environment_value() {
  local variable_name="$1"

  awk -v wanted="${variable_name}" '
    index($0, wanted "=") == 1 {
      print substr($0, length(wanted) + 2)
      exit
    }
  ' <<<"${COMPOSE_ENVIRONMENT}"
}

wait_for_https_endpoint() {
  local endpoint_path="$1"
  local endpoint_name="$2"
  local deadline=$((SECONDS + READY_TIMEOUT_SECONDS))
  local endpoint_url

  endpoint_url="$(
    printf 'https://%s:%s%s' \
      "${BROADSEA_HOST}" \
      "${HTTPS_HOST_PORT}" \
      "${endpoint_path}"
  )"

  echo "Waiting for ${endpoint_name}: ${endpoint_url}"

  while ((SECONDS < deadline)); do
    # --insecure is used only for the local readiness probe.
    # Certificate trust and hostname validation are handled separately.
    if curl \
      --silent \
      --fail \
      --location \
      --insecure \
      --max-time 10 \
      --resolve \
      "${BROADSEA_HOST}:${HTTPS_HOST_PORT}:${HTTPS_PROBE_ADDRESS}" \
      "${endpoint_url}" \
      >/dev/null 2>&1
    then
      echo "Ready: ${endpoint_name}"
      return 0
    fi

    sleep 10
  done

  show_failure_details
  die "${endpoint_name} did not become ready within ${READY_TIMEOUT_SECONDS} seconds"
}

require_command docker
require_command curl
require_command awk
require_command grep

docker compose version >/dev/null 2>&1 ||
  die "Docker Compose v2 is not available"

docker info >/dev/null 2>&1 ||
  die "The Docker daemon is unavailable or your user lacks access"

[[ -f "${COMPOSE_FILE}" ]] ||
  die "VM2 Compose file not found: ${COMPOSE_FILE}"

[[ -f "${ENV_FILE}" ]] ||
  die "VM2 environment file not found: ${ENV_FILE}

Create it with:

  cp ${SETUP_DIR}/env/vm2.env.example ${SETUP_DIR}/env/vm2.env

Then replace all CHANGE_ME values."

PLACEHOLDER_VARIABLES="$(
  grep -E \
    '^[A-Za-z_][A-Za-z0-9_]*=.*CHANGE_ME' \
    "${ENV_FILE}" |
  cut -d= -f1 ||
  true
)"

if [[ -n "${PLACEHOLDER_VARIABLES}" ]]; then
  echo "The following variables still contain CHANGE_ME:" >&2
  echo "${PLACEHOLDER_VARIABLES}" >&2
  die "Replace all deployment placeholders in ${ENV_FILE}"
fi

[[ "${READY_TIMEOUT_SECONDS}" =~ ^[0-9]+$ ]] ||
  die "VM2_READY_TIMEOUT_SECONDS must be a positive integer"

echo "Validating the VM2 Compose model..."

"${COMPOSE[@]}" config >/dev/null

COMPOSE_ENVIRONMENT="$(
  "${COMPOSE[@]}" config --environment
)"

BROADSEA_HOST="$(
  get_environment_value BROADSEA_HOST
)"

HTTPS_BIND_ADDRESS="$(
  get_environment_value HTTPS_BIND_ADDRESS
)"

HTTPS_HOST_PORT="$(
  get_environment_value HTTPS_HOST_PORT
)"

TLS_CERT_HOST_PATH="$(
  get_environment_value TLS_CERT_HOST_PATH
)"

TLS_KEY_HOST_PATH="$(
  get_environment_value TLS_KEY_HOST_PATH
)"

[[ -n "${BROADSEA_HOST}" ]] ||
  die "BROADSEA_HOST is empty"

[[ "${BROADSEA_HOST}" != *"://"* ]] ||
  die "BROADSEA_HOST must contain only a hostname"

[[ "${HTTPS_HOST_PORT}" =~ ^[0-9]+$ ]] ||
  die "HTTPS_HOST_PORT must be an integer"

[[ -f "${TLS_CERT_HOST_PATH}" ]] ||
  die "TLS certificate not found: ${TLS_CERT_HOST_PATH}"

[[ -f "${TLS_KEY_HOST_PATH}" ]] ||
  die "TLS private key not found: ${TLS_KEY_HOST_PATH}"

HTTPS_PROBE_ADDRESS="${HTTPS_BIND_ADDRESS}"

if [[ "${HTTPS_PROBE_ADDRESS}" == "0.0.0.0" ]]; then
  HTTPS_PROBE_ADDRESS="127.0.0.1"
fi

echo
echo "Starting HAIDAL VM2..."
echo "Compose file : ${COMPOSE_FILE}"
echo "Environment  : ${ENV_FILE}"
echo "HTTPS host   : ${BROADSEA_HOST}"
echo "HTTPS bind   : ${HTTPS_BIND_ADDRESS}:${HTTPS_HOST_PORT}"
echo

if ! "${COMPOSE[@]}" up -d; then
  show_failure_details
  die "VM2 Compose startup failed"
fi

wait_for_https_endpoint \
  "/WebAPI/info" \
  "OHDSI WebAPI"

wait_for_https_endpoint \
  "/atlas/" \
  "OHDSI ATLAS"

echo
echo "HAIDAL VM2 is ready."
echo

"${COMPOSE[@]}" ps