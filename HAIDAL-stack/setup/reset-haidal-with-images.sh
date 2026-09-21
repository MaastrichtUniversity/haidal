#!/usr/bin/env bash
set -euo pipefail

# ------------------------------------------------------------
# HAIDAL DEEP RESET
# Removes only this compose project's containers/networks/volumes
# and images referenced by this compose config/profiles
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
echo "HAIDAL DEEP RESET (PROJECT-SCOPED)"
echo "======================================================"
echo "Project name : ${COMPOSE_PROJECT_NAME}"
echo "Excel path   : ${IBD_EXCEL_HOST_PATH}"
echo "Profiles     : broadsea init ehrbase eos vantage6 etl"
echo

echo "Resolving images from compose config..."
mapfile -t COMPOSE_IMAGES < <(
  docker compose "${COMPOSE_PROFILES[@]}" config --images 2>/dev/null | sort -u || true
)

echo
echo "This will REMOVE only:"
echo "  - containers from this HAIDAL compose project"
echo "  - networks from this HAIDAL compose project"
echo "  - volumes from this HAIDAL compose project"
echo "  - orphan containers in this HAIDAL compose project"
echo "  - images referenced by this HAIDAL compose config"
echo
echo "This will NOT touch unrelated Docker projects directly."
echo

echo "Images detected from compose config:"
if [ "${#COMPOSE_IMAGES[@]}" -eq 0 ]; then
  echo "  (none detected)"
else
  for img in "${COMPOSE_IMAGES[@]}"; do
    echo "  - $img"
  done
fi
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
echo "Removing images referenced by HAIDAL compose config..."
if [ "${#COMPOSE_IMAGES[@]}" -gt 0 ]; then
  for img in "${COMPOSE_IMAGES[@]}"; do
    if docker image inspect "$img" >/dev/null 2>&1; then
      echo "  Removing image: $img"
      docker rmi -f "$img" 2>/dev/null || true
    else
      echo "  Skipping missing image: $img"
    fi
  done
else
  echo "  No compose images found to remove."
fi

echo
echo "Cleaning dangling image/build cache only..."
docker image prune -f >/dev/null 2>&1 || true
docker builder prune -f >/dev/null 2>&1 || true

echo
echo "HAIDAL deep reset completed."
echo "======================================================"