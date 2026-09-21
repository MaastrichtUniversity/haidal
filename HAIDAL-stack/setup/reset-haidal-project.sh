#!/usr/bin/env bash
set -euo pipefail

# ------------------------------------------------------------
# HAIDAL SAFE RESET
# Removes only this compose project's containers/networks/volumes
# ------------------------------------------------------------

export IBD_EXCEL_HOST_PATH="${IBD_EXCEL_HOST_PATH:-../../IBD_ETL/data/ibd_merge.xlsx}"
export COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-haidal}"

COMPOSE_PROFILES=(
  --profile broadsea
  --profile init
  --profile ehrbase
  --profile eos
  --profile vantage6
  --profile etl
)

echo "======================================================"
echo "HAIDAL SAFE RESET (PROJECT-SCOPED)"
echo "======================================================"
echo "Project name : ${COMPOSE_PROJECT_NAME}"
echo "Excel path   : ${IBD_EXCEL_HOST_PATH}"
echo "Profiles     : broadsea init ehrbase eos vantage6 etl"
echo
echo "This will REMOVE only:"
echo "  - containers from this HAIDAL compose project"
echo "  - networks from this HAIDAL compose project"
echo "  - volumes from this HAIDAL compose project"
echo "  - orphan containers in this HAIDAL compose project"
echo
echo "This will NOT remove Docker images."
echo "This will NOT touch unrelated Docker projects."
echo "------------------------------------------------------"

read -r -p "Type YES to continue: " CONFIRM
if [ "$CONFIRM" != "YES" ]; then
  echo "Aborted."
  exit 1
fi

echo
echo "Stopping and removing HAIDAL project resources..."
docker compose "${COMPOSE_PROFILES[@]}" down -v --remove-orphans

echo
echo "HAIDAL safe reset completed."
echo "======================================================"