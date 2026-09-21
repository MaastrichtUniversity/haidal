# HAIDAL ETL Validation

This page documents how to validate that the synthetic IBD demo data was loaded into EHRbase after the ETL process.

## Validation Script

The main validation script is:

```bash
IBD_ETL/run_aql_checks.sh
```

Run from the `IBD_ETL` folder:

```bash
./run_aql_checks.sh
```

To validate one specific subject:

```bash
./run_aql_checks.sh 1
```

## What the Script Checks

The script validates:

* EHRbase reachability and authentication
* Uploaded OPT template count
* EHR count
* Subject mapping count
* Subject namespace consistency
* Total composition count
* Composition count per template
* Optional subject-specific compositions

## Expected Synthetic Demo Counts

For the current synthetic IBD demo dataset, the expected values are:

| Check                                         | Expected value |
| --------------------------------------------- | -------------: |
| Uploaded OPT templates                        |             10 |
| EHRs                                          |            100 |
| Subject mappings                              |            100 |
| Total compositions                            |            133 |
| `generic_static_omop` compositions            |            100 |
| `ibd_generic_clinical_omop` compositions      |             11 |
| `ibd_specific_intake_visit_omop` compositions |             11 |
| `ibd_follow_up_omop` compositions             |             11 |

## Expected Result

A successful validation should end with:

```text
Failures : 0
Warnings : 0
RESULT   : PASS
```

## Host vs Docker URL

When running the script from the host machine, use:

```text
http://127.0.0.1:8080/ehrbase
```

When running from inside Docker containers, use:

```text
http://ehrbase:8080/ehrbase
```

The script defaults to the host URL. For Docker-internal execution, override:

```bash
EHRBASE_BASE_URL=http://ehrbase:8080/ehrbase ./run_aql_checks.sh
```

## Troubleshooting

If the script fails with a connection error, check that EHRbase and its database are running:

```bash
cd HAIDAL-stack/setup
docker compose --env-file .env ps ehrbase ehrdb
docker compose --env-file .env logs --tail=80 ehrbase
```

If the script fails with `401 Unauthorized`, check that the EHRbase credentials in `.env` match the credentials used by the script.
# HAIDAL ETL Validation

This page documents how to validate that the synthetic IBD demo data was loaded into EHRbase after the ETL process.

## Validation Script

The main validation script is:

```bash
IBD_ETL/run_aql_checks.sh
```

Run from the `IBD_ETL` folder:

```bash
./run_aql_checks.sh
```

To validate one specific subject:

```bash
./run_aql_checks.sh 1
```

## What the Script Checks

The script validates:

* EHRbase reachability and authentication
* Uploaded OPT template count
* EHR count
* Subject mapping count
* Subject namespace consistency
* Total composition count
* Composition count per template
* Optional subject-specific compositions

## Expected Synthetic Demo Counts

For the current synthetic IBD demo dataset, the expected values are:

| Check                                         | Expected value |
| --------------------------------------------- | -------------: |
| Uploaded OPT templates                        |             10 |
| EHRs                                          |            100 |
| Subject mappings                              |            100 |
| Total compositions                            |            133 |
| `generic_static_omop` compositions            |            100 |
| `ibd_generic_clinical_omop` compositions      |             11 |
| `ibd_specific_intake_visit_omop` compositions |             11 |
| `ibd_follow_up_omop` compositions             |             11 |

## Expected Result

A successful validation should end with:

```text
Failures : 0
Warnings : 0
RESULT   : PASS
```

## Host vs Docker URL

When running the script from the host machine, use:

```text
http://127.0.0.1:8080/ehrbase
```

When running from inside Docker containers, use:

```text
http://ehrbase:8080/ehrbase
```

The script defaults to the host URL. For Docker-internal execution, override:

```bash
EHRBASE_BASE_URL=http://ehrbase:8080/ehrbase ./run_aql_checks.sh
```

## Troubleshooting

If the script fails with a connection error, check that EHRbase and its database are running:

```bash
cd HAIDAL-stack/setup
docker compose --env-file .env ps ehrbase ehrdb
docker compose --env-file .env logs --tail=80 ehrbase
```

If the script fails with `401 Unauthorized`, check that the EHRbase credentials in `.env` match the credentials used by the script.


## OMOP/CDM Validation

The OMOP validation script checks whether the synthetic IBD demo data was transformed into the OMOP CDM database after the EHRbase → EOS → OMOP flow.

Run from `HAIDAL-stack`:

```bash
./scripts/run_ibd_omop_checks.sh
```

The script validates:

- OMOP database reachability
- OMOP schema/table availability
- Key OMOP table counts
- Basic person/visit/condition data quality checks

### Expected Synthetic IBD OMOP Counts

| OMOP table | Expected count |
|---|---:|
| `omop.person` | 100 |
| `omop.observation` | 90 |
| `omop.condition_occurrence` | 100 |
| `omop.drug_exposure` | 11 |
| `omop.visit_occurrence` | 133 |

A successful validation should end with:

```text
Failures : 0
Warnings : 0
RESULT   : PASS
```

### Manual OMOP Check

From `HAIDAL-stack/setup`:

```bash
docker compose --env-file .env exec haidal-cdm \
  psql -U postgres -d haidal -c "
SELECT 'person' AS table_name, COUNT(*) FROM omop.person
UNION ALL
SELECT 'observation', COUNT(*) FROM omop.observation
UNION ALL
SELECT 'condition_occurrence', COUNT(*) FROM omop.condition_occurrence
UNION ALL
SELECT 'drug_exposure', COUNT(*) FROM omop.drug_exposure
UNION ALL
SELECT 'visit_occurrence', COUNT(*) FROM omop.visit_occurrence;
"
```

Use `\dt omop.*` to list OMOP tables:

```bash
docker compose --env-file .env exec haidal-cdm \
  psql -U postgres -d haidal -c '\dt omop.*'
```

Note: `\dt` without a schema may show no relations because the HAIDAL OMOP tables are stored in the `omop` schema.

### Troubleshooting Empty OMOP Tables

If OMOP tables are empty or counts are lower than expected, first confirm that the EHRbase/openEHR validation passes.

From `HAIDAL-stack`:

```bash
../IBD_ETL/run_aql_checks.sh
```

Then check EOS and related task containers:

```bash
cd setup

docker compose --env-file .env ps eos-tool api-seeder omop-postfix

docker compose --env-file .env logs --tail=120 eos-tool
docker compose --env-file .env logs --tail=120 api-seeder
docker compose --env-file .env logs --tail=120 omop-postfix
```

Confirm that the OMOP database is healthy:

```bash
docker compose --env-file .env ps haidal-cdm
docker compose --env-file .env logs --tail=80 haidal-cdm
```

Confirm that `.env` uses the expected OMOP settings:

```env
CDM_DB_NAME=haidal
CDM_DB_USER=postgres
CDM_SCHEMA=omop
WEBAPI_DB_NAME=postgres
```

### Script Location

The OMOP validation script is stored in the stack-level scripts folder:

```text
HAIDAL-stack/scripts/run_ibd_omop_checks.sh
```

This is intentional because the script validates the stack-level EHRbase → EOS → OMOP flow, while still using expected counts from the synthetic IBD demo dataset.