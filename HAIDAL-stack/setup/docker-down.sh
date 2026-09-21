#!/usr/bin/env bash
set -e

export COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-haidal}"

echo "Bringing down HAIDAL stack (preserving volumes)..."

# The --profile "*" flag ensures Docker Compose finds and stops 
# all containers, regardless of what profile they are under.
docker compose --profile "*" down

echo "HAIDAL stack is down. Your data volumes are safe."
docker ps