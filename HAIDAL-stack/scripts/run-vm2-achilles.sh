#!/usr/bin/env bash
set -Eeuo pipefail

# =============================================================================
# HAIDAL VM2 Controlled Achilles Job
#
# Purpose:
#   Runs the optional Achilles characterization job against the OMOP CDM on VM2.
#
# Behavior:
#   - Calls up-vm2.sh first to confirm that the VM2 services are ready.
#   - Activates the Compose "achilles" profile explicitly.
#   - Refuses to start if another Achilles job is already running.
#   - Runs Achilles as a temporary one-off container.
#   - Returns a failure if the Achilles process exits unsuccessfully.
#
# Achilles is not started automatically with VM2 or after a VM reboot. Run it
# only after the VM1 ETL, EOS, and OMOP postfix workflow has completed and the
# resulting OMOP load is ready for characterization.
#
# By default, WebAPI and ATLAS are not restarted. Use --restart-analytics only
# if deployment testing confirms that a restart is required after Achilles.
# This replaces the old Docker-socket-based atlas-restarter container.
#
# Usage:
#   ./HAIDAL-stack/scripts/run-vm2-achilles.sh
#
# Optional WebAPI and ATLAS restart:
#   ./HAIDAL-stack/scripts/run-vm2-achilles.sh --restart-analytics
#
# Optional environment-file override:
#   VM2_ENV_FILE=/path/to/vm2.env \
#     ./HAIDAL-stack/scripts/run-vm2-achilles.sh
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
UP_VM2_SCRIPT="${SCRIPT_DIR}/up-vm2.sh"

COMPOSE=(
  docker compose
  --env-file "${ENV_FILE}"
  -f "${COMPOSE_FILE}"
)

ACHILLES_COMPOSE=(
  "${COMPOSE[@]}"
  --profile achilles
)

RESTART_ANALYTICS=false

die() {
  echo "ERROR: $*" >&2
  exit 1
}

show_usage() {
  cat <<'USAGE'
Usage:
  run-vm2-achilles.sh
  run-vm2-achilles.sh --restart-analytics

Options:
  --restart-analytics
      Restart WebAPI and ATLAS after Achilles succeeds.

      This preserves the behavior of the old atlas-restarter container
      without mounting the Docker socket inside a container.

  -h, --help
      Show this help.
USAGE
}

case "${1:-}" in
  "")
    ;;

  --restart-analytics)
    RESTART_ANALYTICS=true
    ;;

  -h|--help)
    show_usage
    exit 0
    ;;

  *)
    show_usage >&2
    die "Unknown argument: $1"
    ;;
esac

[[ "$#" -le 1 ]] ||
  die "Only one optional argument is supported"

[[ -x "${UP_VM2_SCRIPT}" ]] ||
  die "VM2 startup script is missing or not executable: ${UP_VM2_SCRIPT}"

[[ -f "${COMPOSE_FILE}" ]] ||
  die "VM2 Compose file not found: ${COMPOSE_FILE}"

[[ -f "${ENV_FILE}" ]] ||
  die "VM2 environment file not found: ${ENV_FILE}"

echo "Checking VM2 readiness before running Achilles..."

VM2_ENV_FILE="${ENV_FILE}" \
  "${UP_VM2_SCRIPT}"

RUNNING_ACHILLES_CONTAINER="$(
  "${ACHILLES_COMPOSE[@]}" ps \
    -q \
    achilles-runner
)"

if [[ -n "${RUNNING_ACHILLES_CONTAINER}" ]]; then
  die "An Achilles job is already running"
fi

echo
echo "============================================================"
echo "Running the controlled VM2 Achilles job"
echo "============================================================"
echo

ACHILLES_EXIT_CODE=0

"${ACHILLES_COMPOSE[@]}" run \
  --rm \
  --no-deps \
  achilles-runner ||
  ACHILLES_EXIT_CODE=$?

if [[ "${ACHILLES_EXIT_CODE}" != "0" ]]; then
  die "Achilles failed with exit code ${ACHILLES_EXIT_CODE}"
fi

echo
echo "Achilles completed successfully."

if [[ "${RESTART_ANALYTICS}" == "true" ]]; then
  echo
  echo "Restarting WebAPI and ATLAS after Achilles..."

  "${COMPOSE[@]}" restart \
    ohdsi-webapi \
    ohdsi-atlas

  echo
  echo "Waiting for VM2 application readiness after restart..."

  VM2_ENV_FILE="${ENV_FILE}" \
    "${UP_VM2_SCRIPT}"
else
  echo
  echo "WebAPI and ATLAS were not restarted."
  echo "Use --restart-analytics only if runtime validation shows it is required."
fi