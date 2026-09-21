#!/usr/bin/env bash
set -Eeuo pipefail

# =============================================================================
# HAIDAL VM1 Core Startup
#
# Purpose:
#   Starts the long-running VM1 services:
#     - EHRbase PostgreSQL
#     - EHRbase
#     - EOS
#
# Behavior:
#   1. Validates the real VM1 environment file and Compose model.
#   2. Starts EHRbase PostgreSQL and EHRbase.
#   3. Waits for authenticated EHRbase API readiness.
#   4. Checks the approved VM1-to-VM2 PostgreSQL route.
#   5. Starts EOS only after EHRbase and VM2 OMOP are reachable.
#
# This script does not run the IBD ETL, EOS seeder, or OMOP postfix jobs.
# Use run-vm1-pipeline.sh for that controlled workflow.
#
# Usage:
#   ./HAIDAL-stack/scripts/up-vm1.sh
#
# Optional overrides:
#   VM1_ENV_FILE=/path/to/vm1.env ./HAIDAL-stack/scripts/up-vm1.sh
#   VM1_READY_TIMEOUT_SECONDS=1200 ./HAIDAL-stack/scripts/up-vm1.sh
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

ENV_FILE="${VM1_ENV_FILE:-${SETUP_DIR}/env/vm1.env}"
COMPOSE_FILE="${SETUP_DIR}/compose.vm1.yaml"
READY_TIMEOUT_SECONDS="${VM1_READY_TIMEOUT_SECONDS:-900}"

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
  echo "=== VM1 container status ==="
  "${COMPOSE[@]}" ps || true

  echo
  echo "=== Recent VM1 logs ==="
  "${COMPOSE[@]}" logs \
    --tail 100 \
    ehrdb \
    ehrbase \
    eos-tool \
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

wait_for_ehrbase() {
  local deadline=$((SECONDS + READY_TIMEOUT_SECONDS))

  echo "Waiting for authenticated EHRbase API: ${EHRBASE_PROBE_URL}"

  while ((SECONDS < deadline)); do
    if curl \
      --silent \
      --fail \
      --max-time 10 \
      --user "${EHRBASE_BASIC_USER}:${EHRBASE_BASIC_PASS}" \
      "${EHRBASE_PROBE_URL}" \
      >/dev/null 2>&1
    then
      echo "Ready: EHRbase"
      return 0
    fi

    sleep 10
  done

  show_failure_details
  die "EHRbase did not become ready within ${READY_TIMEOUT_SECONDS} seconds"
}

wait_for_omop_postgresql() {
  local deadline=$((SECONDS + READY_TIMEOUT_SECONDS))

  echo
  echo "Waiting for VM2 OMOP PostgreSQL:"
  echo "  ${OMOP_DB_HOST}:${OMOP_DB_PORT}"

  while ((SECONDS < deadline)); do
    if timeout 5 \
      bash -c \
      'exec 3<>"/dev/tcp/${1}/${2}"' \
      _ \
      "${OMOP_DB_HOST}" \
      "${OMOP_DB_PORT}" \
      >/dev/null 2>&1
    then
      echo "Ready: VM2 OMOP PostgreSQL TCP endpoint"
      return 0
    fi

    sleep 10
  done

  show_failure_details
  die "VM2 OMOP PostgreSQL is not reachable at ${OMOP_DB_HOST}:${OMOP_DB_PORT}"
}

require_command docker
require_command curl
require_command awk
require_command grep
require_command timeout
require_command bash

docker compose version >/dev/null 2>&1 ||
  die "Docker Compose v2 is not available"

docker info >/dev/null 2>&1 ||
  die "The Docker daemon is unavailable or your user lacks access"

[[ -f "${COMPOSE_FILE}" ]] ||
  die "VM1 Compose file not found: ${COMPOSE_FILE}"

[[ -f "${ENV_FILE}" ]] ||
  die "VM1 environment file not found: ${ENV_FILE}

Create it with:

  cp ${SETUP_DIR}/env/vm1.env.example ${SETUP_DIR}/env/vm1.env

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

[[ "${READY_TIMEOUT_SECONDS}" =~ ^[1-9][0-9]*$ ]] ||
  die "VM1_READY_TIMEOUT_SECONDS must be a positive integer"

echo "Validating the VM1 Compose model..."

"${COMPOSE[@]}" config >/dev/null

COMPOSE_ENVIRONMENT="$(
  "${COMPOSE[@]}" config --environment
)"

EHRBASE_BIND_ADDRESS="$(
  get_environment_value EHRBASE_BIND_ADDRESS
)"

EHRBASE_HOST_PORT="$(
  get_environment_value EHRBASE_HOST_PORT
)"

EHRBASE_BASIC_USER="$(
  get_environment_value EHRBASE_BASIC_USER
)"

EHRBASE_BASIC_PASS="$(
  get_environment_value EHRBASE_BASIC_PASS
)"

ADL_VERSION="$(
  get_environment_value ADL_VERSION
)"

OMOP_DB_HOST="$(
  get_environment_value OMOP_DB_HOST
)"

OMOP_DB_PORT="$(
  get_environment_value OMOP_DB_PORT
)"

[[ -n "${EHRBASE_BIND_ADDRESS}" ]] ||
  die "EHRBASE_BIND_ADDRESS is empty"

[[ "${EHRBASE_HOST_PORT}" =~ ^[0-9]+$ ]] ||
  die "EHRBASE_HOST_PORT must be an integer"

[[ -n "${EHRBASE_BASIC_USER}" ]] ||
  die "EHRBASE_BASIC_USER is empty"

[[ -n "${EHRBASE_BASIC_PASS}" ]] ||
  die "EHRBASE_BASIC_PASS is empty"

[[ -n "${ADL_VERSION}" ]] ||
  die "ADL_VERSION is empty"

[[ -n "${OMOP_DB_HOST}" ]] ||
  die "OMOP_DB_HOST is empty"

[[ "${OMOP_DB_PORT}" =~ ^[0-9]+$ ]] ||
  die "OMOP_DB_PORT must be an integer"

EHRBASE_PROBE_ADDRESS="${EHRBASE_BIND_ADDRESS}"

if [[ "${EHRBASE_PROBE_ADDRESS}" == "0.0.0.0" ]]; then
  EHRBASE_PROBE_ADDRESS="127.0.0.1"
fi

EHRBASE_PROBE_URL="$(
  printf \
    'http://%s:%s/ehrbase/rest/openehr/v1/definition/template/%s' \
    "${EHRBASE_PROBE_ADDRESS}" \
    "${EHRBASE_HOST_PORT}" \
    "${ADL_VERSION}"
)"

echo
echo "Starting the VM1 EHRbase services..."
echo "Compose file : ${COMPOSE_FILE}"
echo "Environment  : ${ENV_FILE}"
echo "EHRbase bind : ${EHRBASE_BIND_ADDRESS}:${EHRBASE_HOST_PORT}"
echo

"${COMPOSE[@]}" up -d ehrdb ehrbase

wait_for_ehrbase
wait_for_omop_postgresql

echo
echo "Starting EOS after EHRbase and VM2 OMOP readiness checks..."

"${COMPOSE[@]}" up \
  -d \
  --no-deps \
  eos-tool

sleep 10

EOS_CONTAINER_ID="$(
  "${COMPOSE[@]}" ps -q eos-tool
)"

[[ -n "${EOS_CONTAINER_ID}" ]] ||
  die "EOS container was not created"

EOS_STATE="$(
  docker inspect \
    --format '{{.State.Status}}' \
    "${EOS_CONTAINER_ID}"
)"

if [[ "${EOS_STATE}" != "running" ]]; then
  show_failure_details
  die "EOS container state is ${EOS_STATE}"
fi

echo
echo "HAIDAL VM1 core services are ready."
echo "The controlled ETL pipeline has not been executed."
echo

"${COMPOSE[@]}" ps