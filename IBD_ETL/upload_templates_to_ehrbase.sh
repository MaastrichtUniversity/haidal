#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# upload_templates_to_ehrbase.sh
# - Bulk upload all *.opt files into EHRbase (adl1.4 by default)
# - Loads configuration from .env next to this script for manual host-side usage
# - Preserves values already provided by Docker Compose
# ============================================================

# --- Resolve directory where THIS script lives ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

# --- Load .env only for manual host-side usage ---
# Do not let .env override values already provided by Docker Compose.
if [[ -f "$ENV_FILE" ]]; then
  ENV_EHRBASE_BASE_URL="${EHRBASE_BASE_URL:-}"
  ENV_EHRBASE_USER="${EHRBASE_USER:-}"
  ENV_EHRBASE_PASSWORD="${EHRBASE_PASSWORD:-}"
  ENV_ADL_VERSION="${ADL_VERSION:-}"

  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a

  [[ -n "$ENV_EHRBASE_BASE_URL" ]] && EHRBASE_BASE_URL="$ENV_EHRBASE_BASE_URL"
  [[ -n "$ENV_EHRBASE_USER" ]] && EHRBASE_USER="$ENV_EHRBASE_USER"
  [[ -n "$ENV_EHRBASE_PASSWORD" ]] && EHRBASE_PASSWORD="$ENV_EHRBASE_PASSWORD"
  [[ -n "$ENV_ADL_VERSION" ]] && ADL_VERSION="$ENV_ADL_VERSION"
fi

# --- Defaults (if not set in .env) ---
EHRBASE_BASE_URL="${EHRBASE_BASE_URL:-http://127.0.0.1:8080/ehrbase}"
EHRBASE_USER="${EHRBASE_USER:-myuser}"
EHRBASE_PASSWORD="${EHRBASE_PASSWORD:-change-me}"
ADL_VERSION="${ADL_VERSION:-adl1.4}"

# OPT_DIR should be relative to repo root. Default points to your repo structure.
OPT_DIR_REL="${OPT_DIR:-IBD_ETL/templates/opt}"
OPT_DIR="$SCRIPT_DIR/$OPT_DIR_REL"

ENDPOINT="${EHRBASE_BASE_URL}/rest/openehr/v1/definition/template/${ADL_VERSION}"

echo "== Upload OPT templates to EHRbase =="
echo "Endpoint : $ENDPOINT"
echo "OPT dir  : $OPT_DIR"
echo "User     : $EHRBASE_USER"
echo

# --- Prereqs ---
command -v curl >/dev/null || { echo "ERROR: curl is not installed."; exit 1; }

# jq is optional; we only use it for pretty listing.
HAS_JQ=1
command -v jq >/dev/null || HAS_JQ=0

# --- Validate OPT directory and files ---
if [[ ! -d "$OPT_DIR" ]]; then
  echo "ERROR: OPT_DIR does not exist: $OPT_DIR"
  echo "Hint: set OPT_DIR in .env (relative to repo root), e.g. OPT_DIR=IBD_ETL/templates/opt"
  exit 1
fi

shopt -s nullglob
opts=( "$OPT_DIR"/*.opt )
shopt -u nullglob

if [[ ${#opts[@]} -eq 0 ]]; then
  echo "ERROR: No .opt files found in: $OPT_DIR"
  echo "Files present:"
  ls -lah "$OPT_DIR" || true
  exit 1
fi

# --- Quick auth sanity check ---
http_code="$(curl -sS -o /dev/null -w "%{http_code}" -u "$EHRBASE_USER:$EHRBASE_PASSWORD" "$ENDPOINT" || true)"
if [[ "$http_code" == "401" ]]; then
  echo "ERROR: Unauthorized (401). Check EHRBASE_USER/EHRBASE_PASSWORD in .env"
  exit 1
fi

# --- Upload all templates ---
fail=0
for f in "${opts[@]}"; do
  echo "Uploading: $(basename "$f")"

  code="$(curl -sS -o /tmp/ehrbase_upload.json -w "%{http_code}" \
    -u "$EHRBASE_USER:$EHRBASE_PASSWORD" \
    -H "Content-Type: application/xml" \
    --data-binary @"$f" \
    "$ENDPOINT" || true)"

  if [[ "$code" == "200" || "$code" == "201" || "$code" == "204" ]]; then
    echo "  -> OK (HTTP $code): Upload successful."
  elif [[ "$code" == "409" ]]; then
    echo "  -> SKIPPED (HTTP 409): Template already exists in EHRbase."
  else
    echo "  -> FAIL (HTTP $code)"
    echo "  -> Response:"
    cat /tmp/ehrbase_upload.json || true
    echo
    fail=1
  fi
done

# --- List templates after upload ---
echo
echo "Templates now in EHRbase:"
if [[ "$HAS_JQ" -eq 1 ]]; then
  curl -sS -u "$EHRBASE_USER:$EHRBASE_PASSWORD" "$ENDPOINT" | jq -r '.[].template_id' || true
else
  echo "(jq not installed; printing raw JSON)"
  curl -sS -u "$EHRBASE_USER:$EHRBASE_PASSWORD" "$ENDPOINT" || true
fi

echo
if [[ "$fail" -eq 0 ]]; then
  echo "DONE: All templates uploaded."
else
  echo "DONE: Some uploads failed. See errors above."
fi

exit "$fail"
