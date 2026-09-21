#!/usr/bin/env bash
set -Eeuo pipefail

SCRIPT_DIR="$(
  cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &&
  pwd
)"

SQL_FILE="${SCRIPT_DIR}/configure-webapi-sources.sql"
POLL_INTERVAL_SECONDS=5
TIMEOUT_SECONDS="${WEBAPI_SOURCE_INIT_TIMEOUT_SECONDS:-900}"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 ||
    die "Required command not found: $1"
}

REQUIRED_VARIABLES=(
  CDM_DB_NAME
  CDM_DB_USER
  CDM_DB_PASSWORD
  WEBAPI_DB_NAME
)

for variable_name in "${REQUIRED_VARIABLES[@]}"; do
  if [[ ! -v "${variable_name}" ]]; then
    die "Required environment variable is not set: ${variable_name}"
  fi

  if [[ -z "${!variable_name}" ]]; then
    die "Required environment variable is empty: ${variable_name}"
  fi
done

[[ -f "${SQL_FILE}" ]] ||
  die "WebAPI source SQL file not found: ${SQL_FILE}"

[[ "${WEBAPI_SOURCE_INIT_TIMEOUT_SECONDS}" =~ ^[1-9][0-9]*$ ]] ||
  die "WEBAPI_SOURCE_INIT_TIMEOUT_SECONDS must be a positive integer"

for database_variable in CDM_DB_NAME WEBAPI_DB_NAME; do
  database_name="${!database_variable}"

  [[ "${database_name}" =~ ^[A-Za-z0-9_.-]+$ ]] ||
    die "${database_variable} contains unsupported characters"
done

require_command base64
require_command psql
require_command tr

export PGHOST="${PGHOST:-haidal-cdm}"
export PGPORT="${PGPORT:-5432}"
export PGDATABASE="${PGDATABASE:-${WEBAPI_DB_NAME}}"
export PGUSER="${PGUSER:-${CDM_DB_USER}}"
export PGPASSWORD="${PGPASSWORD:-${CDM_DB_PASSWORD}}"

deadline=$((SECONDS + WEBAPI_SOURCE_INIT_TIMEOUT_SECONDS))

echo "Waiting for the restored WebAPI source tables..."

while ((SECONDS < deadline)); do
  source_tables_ready="$(
    psql \
      --no-psqlrc \
      --no-password \
      --tuples-only \
      --no-align \
      --command \
      "SELECT
         to_regclass('webapi.source') IS NOT NULL
         AND
         to_regclass('webapi.source_daimon') IS NOT NULL;" \
      2>/dev/null ||
    true
  )"

  if [[ "${source_tables_ready}" == "t" ]]; then
    echo "WebAPI source tables are available."
    break
  fi

  sleep "${POLL_INTERVAL_SECONDS}"
done

if [[ "${source_tables_ready:-}" != "t" ]]; then
  die "WebAPI source tables were not ready within ${WEBAPI_SOURCE_INIT_TIMEOUT_SECONDS} seconds"
fi

echo "Configuring the EUNOMIA and IBD WebAPI sources..."

psql \
  --no-psqlrc \
  --no-password \
  --file "${SQL_FILE}"

echo "WebAPI sources configured successfully."
