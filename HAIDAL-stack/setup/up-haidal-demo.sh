#!/usr/bin/env bash
set -e

# Optional: allow caller to pass an excel path
# usage: IBD_EXCEL_HOST_PATH=/absolute/path/to/file.xlsx ./up-haidal.sh
export IBD_EXCEL_HOST_PATH="${IBD_EXCEL_HOST_PATH:-../../IBD_ETL/data/ibd_merge.xlsx}"
export COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-haidal}"

echo "Starting HAIDAL stack with ETL using file: ${IBD_EXCEL_HOST_PATH}"
docker compose \
  --profile ehrbase \
  --profile etl \
  up -d
# docker compose \
#   --profile broadsea \
#   --profile init \
#   --profile ehrbase \
#   --profile eos \
#   --profile vantage6 \
#   up -d

echo "HAIDAL stack is up."
docker ps -a
echo "ETL logs: docker logs -f ibd-etl"
