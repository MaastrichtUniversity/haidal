#!/usr/bin/env bash
set -euo pipefail


export COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-haidal}"
# Optional: allow caller to pass an excel path
# usage: IBD_EXCEL_HOST_PATH=/absolute/path/to/file.xlsx ./up-haidal.sh
export IBD_EXCEL_HOST_PATH="${IBD_EXCEL_HOST_PATH:-../../IBD_ETL/data/ibd_merge.xlsx}"
if [ ! -f "$IBD_EXCEL_HOST_PATH" ]; then
  echo "ERROR: Required IBD demo Excel file not found."
  echo "Expected path: $IBD_EXCEL_HOST_PATH"
  echo ""
  echo "The repository should include the approved synthetic IBD demo file at:"
  echo "  ../../IBD_ETL/data/ibd_merge.xlsx"
  echo ""
  echo "If you want to use another file, override the path:"
  echo "  IBD_EXCEL_HOST_PATH=/absolute/path/to/ibd_merge.xlsx ./up-haidal.sh"
  exit 1
fi


echo "Starting HAIDAL stack with ETL using file: ${IBD_EXCEL_HOST_PATH}"
time docker compose \
  --profile broadsea \
  --profile init \
  --profile ehrbase \
  --profile eos \
  --profile etl \
  up -d
  # --profile vantage6 \

echo
echo "Waiting for HAIDAL one-time workflow containers to finish..."

docker compose wait ibd-etl api-seeder omop-postfix

echo
echo "HAIDAL ETL/EOS/OMOP workflow completed."
echo "Long-running services such as haidal-cdm, ehrbase, eos-tool, ATLAS and WebAPI remain running."

echo "HAIDAL stack is up."
docker ps -a
echo "ETL logs: docker logs -f ibd-etl"
