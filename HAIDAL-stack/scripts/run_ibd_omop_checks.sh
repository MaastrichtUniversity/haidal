#!/usr/bin/env bash
set -euo pipefail

# ===========================
# File: run_omop_checks.sh
# Location: IBD_ETL/run_omop_checks.sh
# Usage:
#   ./run_omop_checks.sh
#
# Host-side OMOP/CDM validation script for the HAIDAL synthetic IBD demo.
# It validates that EOS / OMOP loading produced expected records.
# ===========================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STACK_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
COMPOSE_DIR="${COMPOSE_DIR:-$STACK_DIR/setup}"
ENV_FILE="$COMPOSE_DIR/.env"

if [[ ! -f "$COMPOSE_DIR/compose.yaml" ]]; then
  echo "FAIL: compose.yaml not found at: $COMPOSE_DIR"
  echo "Set COMPOSE_DIR if your HAIDAL-stack/setup folder is elsewhere."
  exit 1
fi

if [[ -f "$ENV_FILE" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
fi

CDM_DB_NAME="${CDM_DB_NAME:-haidal}"
CDM_DB_USER="${CDM_DB_USER:-postgres}"
CDM_DB_PASSWORD="${CDM_DB_PASSWORD:-postgres}"
CDM_SCHEMA="${CDM_SCHEMA:-omop}"

EXPECTED_PERSON_COUNT="${EXPECTED_PERSON_COUNT:-100}"
EXPECTED_OBSERVATION_COUNT="${EXPECTED_OBSERVATION_COUNT:-90}"
EXPECTED_CONDITION_OCCURRENCE_COUNT="${EXPECTED_CONDITION_OCCURRENCE_COUNT:-100}"
EXPECTED_DRUG_EXPOSURE_COUNT="${EXPECTED_DRUG_EXPOSURE_COUNT:-11}"
EXPECTED_VISIT_OCCURRENCE_COUNT="${EXPECTED_VISIT_OCCURRENCE_COUNT:-133}"

FAILURES=0
WARNINGS=0

pass() {
  echo "PASS: $*"
}

warn() {
  echo "WARN: $*"
  WARNINGS=$((WARNINGS + 1))
}

fail() {
  echo "FAIL: $*"
  FAILURES=$((FAILURES + 1))
}

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    fail "Required command not found: $1"
    exit 1
  fi
}

psql_exec() {
  local sql="$1"

  (
    cd "$COMPOSE_DIR"
    PGPASSWORD="$CDM_DB_PASSWORD" docker compose --env-file .env exec -T haidal-cdm \
      psql -v ON_ERROR_STOP=1 \
      -U "$CDM_DB_USER" \
      -d "$CDM_DB_NAME" \
      -Atc "$sql"
  )
}

check_table_count() {
  local table="$1"
  local expected="$2"
  local actual

  actual="$(psql_exec "SELECT COUNT(*) FROM ${CDM_SCHEMA}.${table};")"

  if [[ "$actual" == "$expected" ]]; then
    pass "${CDM_SCHEMA}.${table} count = $actual"
  else
    warn "${CDM_SCHEMA}.${table} count = $actual, expected $expected"
  fi
}

echo "== HAIDAL OMOP/CDM Post-ETL Validation =="
echo "Compose dir : $COMPOSE_DIR"
echo "Database    : $CDM_DB_NAME"
echo "Schema      : $CDM_SCHEMA"
echo "User        : $CDM_DB_USER"
echo

need_cmd docker

echo "== 1) Preflight: OMOP database reachable =="
if psql_exec "SELECT 1;" >/dev/null; then
  pass "OMOP database is reachable"
else
  fail "OMOP database is not reachable"
  echo "Check:"
  echo "  cd $COMPOSE_DIR"
  echo "  docker compose --env-file .env ps haidal-cdm"
  echo "  docker compose --env-file .env logs --tail=80 haidal-cdm"
  exit 1
fi
echo

echo "== 2) OMOP schema/table availability =="
TABLE_COUNT="$(psql_exec "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${CDM_SCHEMA}';")"

if [[ "$TABLE_COUNT" -gt 0 ]]; then
  pass "Schema ${CDM_SCHEMA} contains $TABLE_COUNT table(s)"
else
  fail "Schema ${CDM_SCHEMA} has no tables"
fi

echo "Sample tables:"
psql_exec "SELECT table_schema || '.' || table_name FROM information_schema.tables WHERE table_schema='${CDM_SCHEMA}' ORDER BY table_name LIMIT 20;" \
  | sed 's/^/  - /'
echo

echo "== 3) Key OMOP table counts =="
check_table_count "person" "$EXPECTED_PERSON_COUNT"
check_table_count "observation" "$EXPECTED_OBSERVATION_COUNT"
check_table_count "condition_occurrence" "$EXPECTED_CONDITION_OCCURRENCE_COUNT"
check_table_count "drug_exposure" "$EXPECTED_DRUG_EXPOSURE_COUNT"
check_table_count "visit_occurrence" "$EXPECTED_VISIT_OCCURRENCE_COUNT"
echo

echo "== 4) Basic data quality checks =="

NULL_PERSON_IDS="$(psql_exec "SELECT COUNT(*) FROM ${CDM_SCHEMA}.person WHERE person_id IS NULL;")"
if [[ "$NULL_PERSON_IDS" == "0" ]]; then
  pass "No NULL person_id values in person"
else
  fail "$NULL_PERSON_IDS NULL person_id value(s) found in person"
fi

VISITS_WITHOUT_PERSON="$(psql_exec "SELECT COUNT(*) FROM ${CDM_SCHEMA}.visit_occurrence WHERE person_id IS NULL;")"
if [[ "$VISITS_WITHOUT_PERSON" == "0" ]]; then
  pass "No visit_occurrence rows with NULL person_id"
else
  fail "$VISITS_WITHOUT_PERSON visit_occurrence row(s) have NULL person_id"
fi

CONDITIONS_WITHOUT_PERSON="$(psql_exec "SELECT COUNT(*) FROM ${CDM_SCHEMA}.condition_occurrence WHERE person_id IS NULL;")"
if [[ "$CONDITIONS_WITHOUT_PERSON" == "0" ]]; then
  pass "No condition_occurrence rows with NULL person_id"
else
  fail "$CONDITIONS_WITHOUT_PERSON condition_occurrence row(s) have NULL person_id"
fi
echo

UNKNOWN_GENDER_COUNT="$(psql_exec "SELECT COUNT(*) FROM ${CDM_SCHEMA}.person WHERE gender_concept_id = 0 OR gender_concept_id IS NULL;")"

if [[ "$UNKNOWN_GENDER_COUNT" == "0" ]]; then
  pass "No unknown or NULL gender_concept_id values in person"
else
  warn "$UNKNOWN_GENDER_COUNT person row(s) have gender_concept_id = 0 or NULL"
fi

echo "== Summary =="
echo "Failures : $FAILURES"
echo "Warnings : $WARNINGS"

if [[ "$FAILURES" -gt 0 ]]; then
  echo "RESULT   : FAIL"
  exit 1
fi

if [[ "$WARNINGS" -gt 0 ]]; then
  echo "RESULT   : PASS with warnings"
else
  echo "RESULT   : PASS"
fi