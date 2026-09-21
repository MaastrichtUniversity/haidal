# HAIDAL Mapping Limitations and Post-Processing Notes

This page documents known mapping limitations in the current HAIDAL synthetic IBD Proof of Concept and explains which values are handled by ETL, EOS, OMOP, or post-processing steps.

## Scope

The current HAIDAL PoC demonstrates the following flow:

```text
Synthetic IBD Excel
  -> IBD_ETL
  -> EHRbase / openEHR compositions
  -> EOS / OMOCL mapping
  -> OMOP CDM
  -> OMOP post-processing
```

The current mapping is sufficient for validating the technical flow from Excel to openEHR and OMOP, but not all mapping behavior should be considered final or production-ready.

## Demographic Mapping

The current synthetic IBD dataset contains demographic values such as source subject identifier, date of birth, and gender.

In the current PoC, OMOP `person` records are created during the openEHR-to-OMOP flow, but selected demographic fields are corrected or completed by a post-processing step.

The important OMOP table is:

```text
omop.person
```

The fields checked for the current PoC are:

| OMOP field | Meaning |
|---|---|
| `person_id` | OMOP internal person identifier |
| `person_source_value` | Source subject identifier from the synthetic IBD dataset |
| `gender_concept_id` | OMOP gender concept identifier |
| `year_of_birth` | Birth year |
| `month_of_birth` | Birth month |
| `day_of_birth` | Birth day |

## Current `omop-postfix` Behavior

The `omop-postfix` step is a temporary post-processing step used in the PoC to complete selected OMOP values after the main EOS mapping has run.

In the current setup, the post-processing flow is used to populate or fix demographic fields in `omop.person`, including:

```text
person_source_value
year_of_birth
month_of_birth
day_of_birth
gender_concept_id
```

It also supports related post-processing needed for the synthetic demo flow, such as observation period and selected drug exposure handling.

## Known Limitation

The current limitation is that demographic mapping is not fully handled as a final formal EOS/OMOCL mapping step.

Instead, some demographic values are added or corrected afterwards by the `omop-postfix` step.

This means:

- the current PoC output is valid for demonstrating the technical flow
- the demographic values can be checked in `omop.person`
- the post-processing step must be documented and executed for the current demo result
- the approach should be treated as temporary until demographic handling is moved into the formal ETL/EOS mapping configuration

## Intended Future Solution

The intended future solution is to handle demographic mapping directly in the ETL/EOS mapping flow instead of relying on a postfix correction step.

For a future mapping version, demographic handling should ideally be:

- explicit in the mapping configuration
- traceable from source Excel column to openEHR value and OMOP field
- validated by automated checks
- documented as part of the mapping register
- no longer dependent on a separate correction container for standard demographic fields

## Validation SQL

Run these commands from `HAIDAL-stack/setup`.

### Demographic completeness check

```bash
docker compose --env-file .env exec haidal-cdm \
  psql -U postgres -d haidal -c "
SELECT
  COUNT(*) AS person_count,
  COUNT(person_source_value) AS person_source_value_count,
  COUNT(year_of_birth) AS year_of_birth_count,
  COUNT(month_of_birth) AS month_of_birth_count,
  COUNT(day_of_birth) AS day_of_birth_count,
  COUNT(gender_concept_id) AS gender_concept_id_count
FROM omop.person;
"
```

Expected result for the current synthetic IBD demo:

| Field | Expected count |
|---|---:|
| `person_count` | 100 |
| `person_source_value_count` | 100 |
| `year_of_birth_count` | 100 |
| `month_of_birth_count` | 100 |
| `day_of_birth_count` | 100 |
| `gender_concept_id_count` | 100 |

### Inspect sample PERSON rows

```bash
docker compose --env-file .env exec haidal-cdm \
  psql -U postgres -d haidal -c "
SELECT
  person_id,
  person_source_value,
  gender_concept_id,
  year_of_birth,
  month_of_birth,
  day_of_birth
FROM omop.person
ORDER BY person_id
LIMIT 10;
"
```

### Check gender concept distribution

```bash
docker compose --env-file .env exec haidal-cdm \
  psql -U postgres -d haidal -c "
SELECT
  gender_concept_id,
  COUNT(*) AS person_count
FROM omop.person
GROUP BY gender_concept_id
ORDER BY gender_concept_id;
"
```

Expected OMOP gender concept IDs used in this PoC:

| Concept ID | Meaning |
|---:|---|
| `8507` | Male |
| `8532` | Female |
| `0` | Unknown / unmapped / not supplied |

A `gender_concept_id` value of `0` is not a technical failure, but it should be reviewed because it means the source value was unknown, unmapped, or not supplied.

### Check unknown or unmapped gender values

```bash
docker compose --env-file .env exec haidal-cdm \
  psql -U postgres -d haidal -c "
SELECT
  COUNT(*) AS unknown_or_unmapped_gender_count
FROM omop.person
WHERE gender_concept_id = 0
   OR gender_concept_id IS NULL;
"
```

This check should be interpreted as a warning check, not a hard failure, because OMOP allows `0` to represent unknown or unmapped concept values.

## Current Demo Result

For the current synthetic IBD demo, the demographic completeness query returned:

```text
person_count                 = 100
person_source_value_count    = 100
year_of_birth_count          = 100
month_of_birth_count         = 100
day_of_birth_count           = 100
gender_concept_id_count      = 100
```

A sample inspection showed valid source identifiers and birth-date components in `omop.person`.

One inspected sample row showed:

```text
gender_concept_id = 0
```

This should be interpreted as unknown, unmapped, or not supplied gender rather than a missing database value.

## What Evaluators Should Check

Evaluators can check demographic mapping in OMOP using:

```sql
SELECT
  person_id,
  person_source_value,
  gender_concept_id,
  year_of_birth,
  month_of_birth,
  day_of_birth
FROM omop.person
ORDER BY person_id
LIMIT 20;
```

They can also check completeness using:

```sql
SELECT
  COUNT(*) AS person_count,
  COUNT(person_source_value) AS person_source_value_count,
  COUNT(year_of_birth) AS year_of_birth_count,
  COUNT(month_of_birth) AS month_of_birth_count,
  COUNT(day_of_birth) AS day_of_birth_count,
  COUNT(gender_concept_id) AS gender_concept_id_count
FROM omop.person;
```

For the current synthetic IBD PoC, the expected person count is:

```text
100
```

## Evaluation Note

When explaining this to evaluators, use the following wording:

```text
The current HAIDAL PoC successfully creates OMOP PERSON records for all 100 synthetic IBD subjects. Demographic fields such as source subject identifier and date of birth are populated in OMOP PERSON. However, part of this demographic completion is currently handled by an omop-postfix step after the main EOS mapping. This is documented as a temporary PoC workaround. The intended future improvement is to move demographic handling into the formal ETL/EOS mapping configuration so that it is fully traceable and does not require a separate correction step.
```

## Related Validation

The main OMOP validation script is:

```text
HAIDAL-stack/scripts/run_ibd_omop_checks.sh
```

The script validates the main synthetic IBD OMOP counts and basic data quality checks.

The demographic checks in this document can be used as additional manual validation when explaining the current PERSON table behavior.