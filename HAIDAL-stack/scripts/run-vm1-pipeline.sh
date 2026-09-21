#!/usr/bin/env bash
set -Eeuo pipefail

# =============================================================================
# HAIDAL VM1 Controlled ETL / EOS Pipeline
#
# Purpose:
#   Runs the one-off VM1 data-processing workflow in the required order:
#     1. Upload templates and load the approved IBD input into EHRbase.
#     2. Trigger EOS to convert openEHR data into OMOP on VM2.
#     3. Apply the controlled OMOP demographic postfix workaround.
#
# Behavior:
#   - Calls up-vm1.sh first to validate and start the VM1 core services.
#   - Confirms that the configured IBD input file exists.
#   - Refuses to interrupt a pipeline job that is already running.
#   - Removes only previously stopped pipeline containers.
#   - Waits for every job and verifies its container exit code.
#   - Stops immediately if any pipeline step fails.
#
# This workflow writes data to EHRbase and OMOP. Run it only with an approved
# synthetic or properly authorized input file.
#
# The pipeline is never started automatically after a VM reboot.
# Achilles is run separately on VM2 after the OMOP load is validated.
#
# Usage:
#   ./HAIDAL-stack/scripts/run-vm1-pipeline.sh
#
# Optional environment-file override:
#   VM1_ENV_FILE=/path/to/vm1.env \
#     ./HAIDAL-stack/scripts/run-vm1-pipeline.sh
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
UP_VM1_SCRIPT="${SCRIPT_DIR}/up-vm1.sh"

COMPOSE=(
  docker compose
  --env-file "${ENV_FILE}"
  -f "${COMPOSE_FILE}"
)

PIPELINE_COMPOSE=(
  "${COMPOSE[@]}"
  --profile pipeline
)

PIPELINE_SERVICES=(
  ibd-etl
  api-seeder
  omop-postfix
)

die() {
  echo "ERROR: $*" >&2
  exit 1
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

show_job_logs() {
  local service_name="$1"

  echo
  echo "=== Recent ${service_name} logs ==="

  "${PIPELINE_COMPOSE[@]}" logs \
    --no-color \
    --tail 200 \
    "${service_name}" \
    || true
}

ensure_pipeline_is_not_running() {
  local service_name
  local running_container_id

  for service_name in "${PIPELINE_SERVICES[@]}"; do
    running_container_id="$(
      "${PIPELINE_COMPOSE[@]}" ps \
        -q \
        "${service_name}"
    )"

    if [[ -n "${running_container_id}" ]]; then
      die "Pipeline service is already running: ${service_name}"
    fi
  done
}

run_job() {
  local service_name="$1"
  local job_description="$2"
  local wait_status=0
  local container_id
  local container_state
  local container_exit_code

  echo
  echo "============================================================"
  echo "${job_description}"
  echo "Service: ${service_name}"
  echo "============================================================"

  "${PIPELINE_COMPOSE[@]}" up \
    -d \
    --no-deps \
    --force-recreate \
    "${service_name}"

  echo "Waiting for ${service_name} to finish..."

  "${PIPELINE_COMPOSE[@]}" wait \
    "${service_name}" ||
    wait_status=$?

  container_id="$(
    "${PIPELINE_COMPOSE[@]}" ps \
      -a \
      -q \
      "${service_name}"
  )"

  [[ -n "${container_id}" ]] ||
    die "Unable to find the ${service_name} container"

  container_state="$(
    docker inspect \
      --format '{{.State.Status}}' \
      "${container_id}"
  )"

  container_exit_code="$(
    docker inspect \
      --format '{{.State.ExitCode}}' \
      "${container_id}"
  )"

  if [[ "${container_state}" != "exited" ]]; then
    show_job_logs "${service_name}"
    die "${service_name} ended in unexpected state: ${container_state}"
  fi

  if [[ "${container_exit_code}" != "0" ]]; then
    show_job_logs "${service_name}"
    die "${service_name} failed with exit code ${container_exit_code}"
  fi

  if [[ "${wait_status}" != "0" ]]; then
    echo "Warning: docker compose wait returned ${wait_status}," \
      "but the verified container exit code is 0."
  fi

  echo "Completed successfully: ${service_name}"
}

[[ -x "${UP_VM1_SCRIPT}" ]] ||
  die "VM1 startup script is missing or not executable: ${UP_VM1_SCRIPT}"

[[ -f "${COMPOSE_FILE}" ]] ||
  die "VM1 Compose file not found: ${COMPOSE_FILE}"

[[ -f "${ENV_FILE}" ]] ||
  die "VM1 environment file not found: ${ENV_FILE}

Create it with:

  cp ${SETUP_DIR}/env/vm1.env.example ${SETUP_DIR}/env/vm1.env

Then replace all CHANGE_ME values."

echo "Preparing the VM1 core services..."

VM1_ENV_FILE="${ENV_FILE}" \
  "${UP_VM1_SCRIPT}"

echo
echo "Validating the pipeline Compose model..."

"${PIPELINE_COMPOSE[@]}" config >/dev/null

COMPOSE_ENVIRONMENT="$(
  "${PIPELINE_COMPOSE[@]}" config --environment
)"

IBD_EXCEL_HOST_PATH="$(
  get_environment_value IBD_EXCEL_HOST_PATH
)"

[[ -n "${IBD_EXCEL_HOST_PATH}" ]] ||
  die "IBD_EXCEL_HOST_PATH is empty"

if [[ "${IBD_EXCEL_HOST_PATH}" = /* ]]; then
  RESOLVED_INPUT_PATH="${IBD_EXCEL_HOST_PATH}"
else
  RESOLVED_INPUT_PATH="${SETUP_DIR}/${IBD_EXCEL_HOST_PATH}"
fi

[[ -f "${RESOLVED_INPUT_PATH}" ]] ||
  die "Approved IBD input file not found: ${RESOLVED_INPUT_PATH}"

echo
echo "Approved input file: ${RESOLVED_INPUT_PATH}"
echo

ensure_pipeline_is_not_running

echo "Removing previously stopped pipeline containers..."

"${PIPELINE_COMPOSE[@]}" rm \
  --force \
  ibd-etl \
  api-seeder \
  omop-postfix

run_job \
  "ibd-etl" \
  "Step 1 of 3 — Upload templates and load IBD data into EHRbase"

run_job \
  "api-seeder" \
  "Step 2 of 3 — Trigger EOS openEHR-to-OMOP conversion"

run_job \
  "omop-postfix" \
  "Step 3 of 3 — Apply the controlled OMOP demographic postfix"

echo
echo "============================================================"
echo "VM1 pipeline completed successfully."
echo "============================================================"
echo
echo "Achilles has not been run."
echo "Run it separately on VM2 after validating the OMOP load."
echo

"${PIPELINE_COMPOSE[@]}" ps \
  -a \
  ibd-etl \
  api-seeder \
  omop-postfix