#!/usr/bin/env bash
set -euo pipefail

# ===========================
# File: run_aql_checks.sh
# Location: IBD_ETL/run_aql_checks.sh
# Usage:
#   ./run_aql_checks.sh
#   ./run_aql_checks.sh <SUBJECT_ID>
#
# Host-side validation script for EHRbase after HAIDAL IBD ETL.
# Default URL is for host/laptop execution.
# For Docker-internal execution, override:
#   EHRBASE_BASE_URL=http://ehrbase:8080/ehrbase ./run_aql_checks.sh
# ===========================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"

if [[ -f "$ENV_FILE" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
fi

EHRBASE_BASE_URL="${EHRBASE_BASE_URL:-http://127.0.0.1:8080/ehrbase}"
EHRBASE_USER="${EHRBASE_USER:-myuser}"
EHRBASE_PASSWORD="${EHRBASE_PASSWORD:-change-me}"
SUBJECT_ID="${1:-}"

AQL_ENDPOINT="${EHRBASE_BASE_URL}/rest/openehr/v1/query/aql"
TEMPLATE_ENDPOINT="${EHRBASE_BASE_URL}/rest/openehr/v1/definition/template/adl1.4"

EXPECTED_EHR_COUNT="${EXPECTED_EHR_COUNT:-100}"
EXPECTED_COMPOSITION_COUNT="${EXPECTED_COMPOSITION_COUNT:-133}"

EXPECTED_TEMPLATES=(
  "generic_static_omop:100"
  "ibd_generic_clinical_omop:11"
  "ibd_specific_intake_visit_omop:11"
  "ibd_follow_up_omop:11"
)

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

post_aql() {
  local query="$1"

  curl -fsS -u "${EHRBASE_USER}:${EHRBASE_PASSWORD}" \
    -H "Content-Type: application/json" \
    -X POST \
    "$AQL_ENDPOINT" \
    -d "$(jq -n --arg q "$query" '{q: $q}')"
}

json_has_error() {
  jq -e 'has("error")' >/dev/null 2>&1
}

echo "== HAIDAL EHRbase AQL Post-ETL Validation =="
echo "Endpoint : $AQL_ENDPOINT"
echo "User     : $EHRBASE_USER"
if [[ -n "$SUBJECT_ID" ]]; then
  echo "Subject  : $SUBJECT_ID"
else
  echo "Subject  : (not set)  -> pass as arg: ./run_aql_checks.sh <SUBJECT_ID>"
fi
echo

need_cmd curl
need_cmd jq

echo "== 1) Preflight: EHRbase reachable =="
if curl -fsS -u "${EHRBASE_USER}:${EHRBASE_PASSWORD}" "$TEMPLATE_ENDPOINT" >/tmp/haidal_templates.json; then
  pass "EHRbase reachable and authentication works"
else
  fail "EHRbase is not reachable or authentication failed"
  echo "Check:"
  echo "  docker compose --env-file .env ps ehrbase ehrdb"
  echo "  docker compose --env-file .env logs --tail=80 ehrbase"
  exit 1
fi
echo

echo "== 2) Uploaded OPT templates =="
TEMPLATE_COUNT="$(jq 'length' /tmp/haidal_templates.json 2>/dev/null || echo 0)"
if [[ "$TEMPLATE_COUNT" -gt 0 ]]; then
  pass "Uploaded template count = $TEMPLATE_COUNT"
  jq -r '.[].template_id // .[].templateId // empty' /tmp/haidal_templates.json 2>/dev/null | sort | sed 's/^/  - /' || true
else
  warn "No uploaded templates detected or template list format was unexpected"
fi
echo

echo "== 3) EHR count =="
EHR_JSON="$(post_aql "SELECT e/ehr_id/value AS ehr_id FROM EHR e")"

if jq -e 'has("error")' <<< "$EHR_JSON" >/dev/null; then
  fail "EHR count query failed: $(jq -r '.message' <<< "$EHR_JSON")"
else
  EHR_COUNT="$(jq -r '.meta.resultsize // (.rows | length)' <<< "$EHR_JSON")"

  if [[ "$EHR_COUNT" -eq "$EXPECTED_EHR_COUNT" ]]; then
    pass "EHR count = $EHR_COUNT"
  else
    warn "EHR count = $EHR_COUNT, expected $EXPECTED_EHR_COUNT"
  fi
fi
echo

echo "== 4) Subject mapping count =="
SUBJECT_JSON="$(post_aql "SELECT e/ehr_id/value AS ehr_id, e/ehr_status/subject/external_ref/id/value AS subject_id, e/ehr_status/subject/external_ref/namespace AS namespace FROM EHR e")"

if jq -e 'has("error")' <<< "$SUBJECT_JSON" >/dev/null; then
  fail "Subject mapping query failed: $(jq -r '.message' <<< "$SUBJECT_JSON")"
else
  SUBJECT_COUNT="$(jq -r '.meta.resultsize // (.rows | length)' <<< "$SUBJECT_JSON")"

  if [[ "$SUBJECT_COUNT" -eq "$EXPECTED_EHR_COUNT" ]]; then
    pass "Subject mappings = $SUBJECT_COUNT"
  else
    warn "Subject mappings = $SUBJECT_COUNT, expected $EXPECTED_EHR_COUNT"
  fi

  NON_IBD_NAMESPACE_COUNT="$(jq '[.rows[] | select(.[2] != "IBD-COHORT")] | length' <<< "$SUBJECT_JSON")"
  if [[ "$NON_IBD_NAMESPACE_COUNT" -eq 0 ]]; then
    pass "All subject mappings use namespace IBD-COHORT"
  else
    warn "$NON_IBD_NAMESPACE_COUNT subject mappings do not use namespace IBD-COHORT"
  fi
fi
echo

echo "== 5) Composition count and template distribution =="
COMPOSITION_JSON="$(post_aql "SELECT c/name/value AS composition_name, c/archetype_details/template_id/value AS template_id, c/uid/value AS composition_uid FROM COMPOSITION c LIMIT 1000")"

if jq -e 'has("error")' <<< "$COMPOSITION_JSON" >/dev/null; then
  fail "Composition query failed: $(jq -r '.message' <<< "$COMPOSITION_JSON")"
else
  COMPOSITION_COUNT="$(jq -r '.meta.resultsize // (.rows | length)' <<< "$COMPOSITION_JSON")"

  if [[ "$COMPOSITION_COUNT" -eq "$EXPECTED_COMPOSITION_COUNT" ]]; then
    pass "Composition count = $COMPOSITION_COUNT"
  else
    warn "Composition count = $COMPOSITION_COUNT, expected $EXPECTED_COMPOSITION_COUNT"
  fi

  echo "Template distribution:"
  jq -r '.rows[][1]' <<< "$COMPOSITION_JSON" | sort | uniq -c | sed 's/^/  /'

  echo
  echo "Expected template checks:"
  for item in "${EXPECTED_TEMPLATES[@]}"; do
    template="${item%%:*}"
    expected="${item##*:}"
    actual="$(jq --arg template "$template" '[.rows[] | select(.[1] == $template)] | length' <<< "$COMPOSITION_JSON")"

    if [[ "$actual" -eq "$expected" ]]; then
      pass "$template = $actual"
    else
      warn "$template = $actual, expected $expected"
    fi
  done
fi
echo

if [[ -n "$SUBJECT_ID" ]]; then
  echo "== 6) Compositions for subject ${SUBJECT_ID} =="
  SUBJECT_COMP_JSON="$(post_aql "SELECT e/ehr_status/subject/external_ref/id/value AS subject_id, c/name/value AS composition_name, c/archetype_details/template_id/value AS template_id, c/uid/value AS composition_uid FROM EHR e CONTAINS COMPOSITION c WHERE e/ehr_status/subject/external_ref/id/value = '${SUBJECT_ID}' LIMIT 50")"

  if jq -e 'has("error")' <<< "$SUBJECT_COMP_JSON" >/dev/null; then
    fail "Subject-specific composition query failed: $(jq -r '.message' <<< "$SUBJECT_COMP_JSON")"
  else
    SUBJECT_COMP_COUNT="$(jq -r '.meta.resultsize // (.rows | length)' <<< "$SUBJECT_COMP_JSON")"

    if [[ "$SUBJECT_COMP_COUNT" -gt 0 ]]; then
      pass "Subject ${SUBJECT_ID} has $SUBJECT_COMP_COUNT composition(s)"
      jq -r '.rows[] | "  - " + .[2] + " | " + .[3]' <<< "$SUBJECT_COMP_JSON"
    else
      warn "Subject ${SUBJECT_ID} has no compositions"
    fi
  fi
else
  echo "== 6) Subject-specific composition check skipped =="
  echo "Pass a subject id to enable:"
  echo "  ./run_aql_checks.sh 1"
fi
echo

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