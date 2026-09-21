# IBD Excel → EHRbase ETL

This directory contains the HAIDAL IBD ETL utility for loading an approved IBD Excel workbook into EHRbase using the openEHR REST API and FLAT-format compositions.

It also contains an optional direct OMOP synchronization step used for the current demographic post-processing workaround.

## Purpose

The ETL provides a configurable and reproducible flow from Excel columns to openEHR template paths:

```text
Approved IBD Excel workbook
        ↓
Sheet and column mappings
        ↓
EHR and FLAT composition creation
        ↓
EHRbase
        ↓
EOS
        ↓
OMOP CDM
```

The primary ETL path writes clinical data to EHRbase. EOS subsequently transforms supported openEHR data into OMOP.

A separate `RUN_MODE=omop` path performs the current direct OMOP demographic synchronization workaround. This workaround is documented in the HAIDAL mapping limitations guide.

## Main Files

| File or directory | Purpose |
|---|---|
| `ibd_etl.py` | Reads the Excel workbook, creates EHRs, builds FLAT compositions, uploads compositions, and optionally performs direct OMOP synchronization |
| `mapping.yaml` | Defines sheets, templates, subject identifiers, and Excel-column-to-FLAT-path mappings |
| `.env.example` | Safe example configuration for standalone ETL execution |
| `.env` | Real local ETL configuration; ignored by Git |
| `upload_templates_to_ehrbase.sh` | Uploads OPT templates to EHRbase |
| `run_aql_checks.sh` | Runs post-ETL EHRbase validation queries |
| `templates/opt/` | OPT templates uploaded before ETL execution |
| `data/ibd_merge.xlsx` | Approved synthetic IBD demonstration workbook |

## Demo Input File

The default demonstration input is:

```text
IBD_ETL/data/ibd_merge.xlsx
```

When running from the `IBD_ETL` directory, use:

```text
data/ibd_merge.xlsx
```

The local HAIDAL Docker Compose deployment references the same file from `HAIDAL-stack/setup` as:

```text
../../IBD_ETL/data/ibd_merge.xlsx
```

Inside the ETL container, the file is mounted as:

```text
/data/input.xlsx
```

Only use approved synthetic data or data that has been explicitly authorized for the target environment.

## Requirements

Standalone execution requires:

- Python 3.9 or newer
- A reachable EHRbase instance
- A reachable OMOP PostgreSQL database when using `RUN_MODE=omop`
- The required Python packages
- The approved Excel input file
- The required EHRbase OPT templates

Create a Python virtual environment from the `IBD_ETL` directory:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install --upgrade pip
python -m pip install \
  pandas \
  requests \
  pyyaml \
  openpyxl \
  psycopg2-binary
```

`psycopg2-binary` is required because the ETL module imports PostgreSQL support even when the primary run mode is `ehr`.

## Environment Configuration

### Create the local environment file

From the `IBD_ETL` directory:

```bash
cp .env.example .env
chmod 600 .env
```

Review `.env` before running the ETL.

The real `.env` file is ignored by Git and must never be committed.

### How `.env` is loaded

The helper scripts load `IBD_ETL/.env` themselves:

```text
upload_templates_to_ehrbase.sh
run_aql_checks.sh
```

`ibd_etl.py` does not automatically load `.env`.

Before running `ibd_etl.py` directly, export the values into the current shell:

```bash
set -a
source .env
set +a
```

You can confirm that a non-secret value was loaded with:

```bash
printf '%s\n' "$EHRBASE_BASE_URL"
```

Do not print passwords or complete database DSNs in shared terminal output or CI logs.

### Connection addresses by execution context

Docker service names only resolve inside their Docker networks.

| Execution context | EHRbase URL | OMOP host and port |
|---|---|---|
| Standalone ETL on the local host | `http://127.0.0.1:8080/ehrbase` | `127.0.0.1:5436` |
| ETL inside the local Compose network | `http://ehrbase:8080/ehrbase` | `haidal-cdm:5432` |
| ETL on VM1 | Local VM1 EHRbase service | VM2 private hostname or IP on port `5436` |

Do not use `ehrbase` or `haidal-cdm` from a host-side Python process unless that process is running inside the corresponding Docker network.

### Environment variable reference

| Variable | Required | Example | Purpose |
|---|---|---|---|
| `RUN_MODE` | Optional | `ehr` | Selects `ehr` composition loading or `omop` direct synchronization |
| `EHRBASE_BASE_URL` | Yes | `http://127.0.0.1:8080/ehrbase` | EHRbase base URL; the ETL appends the openEHR REST API path |
| `EHRBASE_API_BASE_URL` | Optional | `http://127.0.0.1:8080/ehrbase/rest/openehr/v1` | Exact API URL; takes precedence over `EHRBASE_BASE_URL` |
| `EHRBASE_USER` | Yes | `myuser` | EHRbase basic-auth username |
| `EHRBASE_PASSWORD` | Yes | `change-me` | EHRbase basic-auth password |
| `EHRBASE_SUBJECT_NAMESPACE` | Optional | `IBD-COHORT` | Namespace stored in each EHR subject external reference |
| `OMOP_DB_HOST` | Required for OMOP mode | `127.0.0.1` | OMOP PostgreSQL hostname |
| `OMOP_DB_PORT` | Required for OMOP mode | `5436` | OMOP PostgreSQL host port |
| `CDM_DB_NAME` | Required for OMOP mode | `haidal` | OMOP database name |
| `CDM_DB_USER` | Required for OMOP mode | `postgres` | OMOP database username |
| `CDM_DB_PASSWORD` | Required for OMOP mode | `postgres` | OMOP database password for the validated local PoC |
| `CDM_SCHEMA` | Required for OMOP mode | `omop` | OMOP schema; the current direct synchronization supports only `omop` |
| `OMOP_POSTGRES_DSN` | Optional | Constructed in `.env.example` | Complete PostgreSQL DSN; takes precedence during direct synchronization |
| `OPT_DIR` | Yes for template upload | `templates/opt` | Directory containing OPT templates |
| `ADL_VERSION` | Yes for template upload | `adl1.4` | ADL version used by the template endpoint |

The local `CDM_DB_PASSWORD=postgres` value is intentional for compatibility with the currently validated HAIDAL CDM image. Do not change it in only one location. Any replacement must also be configured consistently in the database container and every client.

## Configuration Precedence

The ETL keeps safe local PoC fallback values in `mapping.yaml`, but deployment-specific values should come from environment variables.

### EHRbase URL

The first available value is used:

1. `EHRBASE_API_BASE_URL`
2. `EHRBASE_BASE_URL`, normalized to include `/rest/openehr/v1`
3. `ehrbase.base_url` from `mapping.yaml`

For example:

```env
EHRBASE_BASE_URL=http://127.0.0.1:8080/ehrbase
```

is normalized internally to:

```text
http://127.0.0.1:8080/ehrbase/rest/openehr/v1
```

### EHRbase credentials and namespace

Environment variables override the corresponding values in `mapping.yaml`:

| Environment variable | YAML fallback |
|---|---|
| `EHRBASE_USER` | `ehrbase.auth.username` |
| `EHRBASE_PASSWORD` | `ehrbase.auth.password` |
| `EHRBASE_SUBJECT_NAMESPACE` | `ehrbase.subject_namespace` |

The aliases `EHRBASE_BASIC_USER` and `EHRBASE_BASIC_PASS` are also supported when the primary ETL variable names are not set.

### OMOP database connection

The individual environment variables override their corresponding `mapping.yaml` values:

| Environment variable | YAML fallback |
|---|---|
| `OMOP_DB_HOST` | `omop.host` |
| `OMOP_DB_PORT` | `omop.port` |
| `CDM_DB_NAME` | `omop.dbname` |
| `CDM_DB_USER` | `omop.user` |
| `CDM_DB_PASSWORD` | `omop.password` |
| `CDM_SCHEMA` | `omop.schema` |

For direct OMOP synchronization:

1. `OMOP_POSTGRES_DSN` is used when defined.
2. Otherwise, a DSN is constructed from the environment-overridden OMOP configuration.
3. If no environment overrides are provided, the safe local values in `mapping.yaml` are used.

The current direct synchronization SQL explicitly targets `omop.*` tables. When `RUN_MODE=omop`, the ETL rejects any `CDM_SCHEMA` value other than `omop`. Supporting another schema requires a separate refactor and integration testing of all data-modifying SQL statements.

An empty environment variable is treated as a configuration error. `OMOP_DB_PORT` must be an integer between `1` and `65535`.

## Mapping Configuration

The `mapping.yaml` file defines the research-specific mapping from the approved Excel workbook to openEHR FLAT paths.

Connection values at the top of the file are safe local PoC fallbacks. Real acceptance or production credentials must not be placed in `mapping.yaml`.

### Connection and namespace structure

```yaml
ehrbase:
  base_url: "http://ehrbase:8080/ehrbase/rest/openehr/v1"
  auth:
    username: myuser
    password: change-me
  subject_namespace: "IBD-COHORT"

omop:
  host: "haidal-cdm"
  port: 5432
  dbname: "haidal"
  user: "postgres"
  password: "postgres"
  schema: "omop"
```

Environment variables should override these connection settings outside the local PoC.

### Sheet configuration

Each Excel sheet is configured under `sheets`:

```yaml
sheets:
  - sheet_name: "gene (2)"
    template_id: "generic_static_omop"
    subject_id_column: "id"
    unique_per_subject: true
    mappings:
      "Datum tijd": "generic_static_omop/context/start_time"
      "Gender-Geslacht": "generic_static_omop/gender/administrative_gender"
```

### Sheet fields

| Field | Description |
|---|---|
| `sheet_name` | Exact Excel worksheet name |
| `template_id` | EHRbase template ID used for generated compositions |
| `subject_id_column` | Excel column containing the subject identifier |
| `unique_per_subject` | When `true`, only one composition is created per subject for that sheet |
| `mappings` | Mapping of Excel column names to openEHR FLAT paths |

Changing a mapping requires validation against:

- The Excel source column and value format
- The installed EHRbase template
- The generated FLAT payload
- The EHRbase composition
- The EOS transformation output
- The target OMOP table and concept identifiers

See the mapping validation and limitation documentation for the complete validation process.

## How the ETL Works

### EHR creation

For each previously unseen subject identifier, the ETL requests a new EHR with:

```text
POST /ehr
```

The subject identifier and configured namespace are stored in the EHR status external reference.

The created EHR identifier is obtained from the response, preferring:

1. `ETag`
2. `Location`
3. Response JSON

The ETL caches the subject-to-EHR relationship during the current run so the same subject is not repeatedly created within that run.

### FLAT composition creation

For each eligible Excel row, the ETL builds a FLAT payload using the configured sheet mappings and submits it to:

```text
POST /ehr/{ehr_id}/composition?templateId={template_id}&format=FLAT
```

Rows are skipped when the subject identifier is missing or when no usable mapped values are available.

### Automatic context defaults

When they are not explicitly supplied, the ETL provides defaults such as:

| FLAT value | Default |
|---|---|
| `ctx/language` | `en` |
| `ctx/territory` | `NL` |
| `ctx/composer_name` | `IBD-ETL` |
| `ctx/time` | Excel date/time value or current UTC time |

Some template-specific payload patching is implemented in `ibd_etl.py`. Therefore, this remains a validated research-specific ETL and should not be described as a completely generic Excel-to-openEHR loader.

### Direct OMOP synchronization

When `RUN_MODE=omop`, the script processes the approved input for demographic values and performs the current direct OMOP post-processing step.

This path requires:

- Reachable EHRbase
- Reachable OMOP PostgreSQL
- Correct EHRbase credentials
- Correct OMOP connection values
- Existing EHR subject references
- `CDM_SCHEMA=omop`; other schema names are currently rejected

The current script selects this path through `RUN_MODE=omop`. The `sync_demographics_to_omop.enabled` value in `mapping.yaml` should not be treated as the primary runtime switch unless the code is explicitly updated to enforce it.

## Bootstrap EHRbase Templates

Upload the required OPT templates before running the ETL.

From the `IBD_ETL` directory:

```bash
cp .env.example .env
chmod 600 .env
```

Update the EHRbase URL and credentials in `.env`, then run:

```bash
chmod +x upload_templates_to_ehrbase.sh
./upload_templates_to_ehrbase.sh
```

The helper reads:

```text
EHRBASE_BASE_URL
EHRBASE_USER
EHRBASE_PASSWORD
OPT_DIR
ADL_VERSION
```

A `401 Unauthorized` response indicates that the ETL credentials do not match the EHRbase basic-auth configuration.

## Running the ETL

Run these commands from the `IBD_ETL` directory.

### Prepare the environment

```bash
set -a
source .env
set +a
```

Confirm the selected non-secret settings:

```bash
printf 'RUN_MODE=%s\n' "$RUN_MODE"
printf 'EHRBASE_BASE_URL=%s\n' "$EHRBASE_BASE_URL"
```

### Composition dry run

```bash
RUN_MODE=ehr python ibd_etl.py \
  --excel data/ibd_merge.xlsx \
  --config mapping.yaml \
  --dry-run
```

Dry-run reads the workbook, applies the configured mappings, builds the composition payloads, and validates the selected execution mode. It does not create EHRs, submit compositions, connect to OMOP PostgreSQL, or modify OMOP data.

### Load EHRs and compositions

```bash
RUN_MODE=ehr python ibd_etl.py \
  --excel data/ibd_merge.xlsx \
  --config mapping.yaml
```

### Run direct OMOP synchronization

Verify the OMOP endpoint and credentials first, then run:

```bash
RUN_MODE=omop python ibd_etl.py \
  --excel data/ibd_merge.xlsx \
  --config mapping.yaml
```

The VM1 deployment must use the VM2 private hostname or IP and host port `5436`. It must not use the local Docker hostname `haidal-cdm`.

### Use a different approved workbook

```bash
RUN_MODE=ehr python ibd_etl.py \
  --excel /absolute/path/to/approved-input.xlsx \
  --config mapping.yaml
```

Do not place confidential or unauthorized workbooks in the repository.

## Post-ETL Validation

### Run the automated EHRbase checks

From `IBD_ETL`:

```bash
chmod +x run_aql_checks.sh
./run_aql_checks.sh
```

The script reads EHRbase configuration from `IBD_ETL/.env`.

Typical host-side local values are:

```env
EHRBASE_BASE_URL=http://127.0.0.1:8080/ehrbase
EHRBASE_USER=myuser
EHRBASE_PASSWORD=change-me
```

Do not use `http://ehrbase:8080` when executing the script directly on the host because `ehrbase` is a Docker-internal hostname.

### Minimum validation evidence

A successful execution should be followed by checks for:

- Uploaded EHRbase templates
- Created EHR identifiers
- Created compositions per template
- Expected subject identifiers
- Expected clinical values through AQL
- EOS processing completion
- Expected OMOP rows
- Correct OMOP concept IDs and source values
- Duplicate or missing OMOP records
- Demographic post-processing results

A successful ETL process exit alone is not sufficient evidence that the complete openEHR-to-OMOP mapping is correct.

## Common Problems

### `ModuleNotFoundError`

Install the complete standalone dependency set:

```bash
python -m pip install \
  pandas \
  requests \
  pyyaml \
  openpyxl \
  psycopg2-binary
```

Use the same Python interpreter for installation and execution:

```bash
python -m pip --version
python ibd_etl.py --help
```

### `Could not resolve host: ehrbase`

The script is running on the host but is using a Docker-internal hostname.

Use:

```env
EHRBASE_BASE_URL=http://127.0.0.1:8080/ehrbase
```

Use `http://ehrbase:8080/ehrbase` only inside the Docker network containing the `ehrbase` service.

### OMOP hostname cannot be resolved

For a host-side local run, use:

```env
OMOP_DB_HOST=127.0.0.1
OMOP_DB_PORT=5436
```

For a container inside the local Compose network, use:

```env
OMOP_DB_HOST=haidal-cdm
OMOP_DB_PORT=5432
```

For the two-VM deployment, VM1 must use the approved VM2 private hostname or IP with port `5436`.

### `401` or `403` from EHRbase

Check:

- `EHRBASE_BASE_URL`
- `EHRBASE_USER`
- `EHRBASE_PASSWORD`
- EHRbase basic-auth configuration
- Whether the selected credentials are intended for basic or admin authentication

For the local PoC, keep these pairs aligned:

```env
EHRBASE_BASIC_USER=myuser
EHRBASE_BASIC_PASS=change-me

EHRBASE_USER=myuser
EHRBASE_PASSWORD=change-me
```

### `400 Bad Request`

Common causes include:

- Invalid FLAT paths
- Incorrect template IDs
- Incorrect value formats
- Payload paths that do not match the installed template

Validate the payload against the actual installed EHRbase template.

### `422 Unprocessable Entity`

Common causes include:

- Missing mandatory template fields
- Incorrect cardinality
- Invalid coded values
- Invalid date/time formats

Inspect the EHRbase response body and validate every required template field.

### Invalid `OMOP_DB_PORT`

`OMOP_DB_PORT` must contain only an integer between `1` and `65535`.

For example:

```env
OMOP_DB_PORT=5436
```

### PostgreSQL authentication failure

Keep these values aligned with the actual database deployment:

```text
OMOP_DB_HOST
OMOP_DB_PORT
CDM_DB_NAME
CDM_DB_USER
CDM_DB_PASSWORD
OMOP_POSTGRES_DSN
```

If `OMOP_POSTGRES_DSN` is defined, it takes precedence during direct OMOP synchronization.

### Empty compositions are skipped

A row may be skipped when:

- The subject identifier is empty
- All mapped source values are empty
- Source columns do not exactly match `mapping.yaml`
- Values are interpreted as missing by the Excel reader

Check the exact worksheet and column names, including whitespace and punctuation.

## Security and Repository Hygiene

Never commit:

```text
IBD_ETL/.env
HAIDAL-stack/setup/.env
HAIDAL-stack/setup/env/vm1.env
HAIDAL-stack/setup/env/vm2.env
```

Only commit safe examples:

```text
IBD_ETL/.env.example
HAIDAL-stack/setup/.env.example
HAIDAL-stack/setup/env/vm1.env.example
HAIDAL-stack/setup/env/vm2.env.example
```

Additional rules:

- Do not place real passwords in `mapping.yaml`.
- Do not commit real patient data.
- Do not print database DSNs containing passwords in logs.
- Do not reuse local demonstration credentials in acceptance or production.
- Keep real deployment environment files readable only by the deployment account.
- Treat the approved synthetic IBD workbook according to the repository’s agreed data policy.

Before committing, check tracked environment files:

```bash
git ls-files |
grep -E '(^|/)\.env($|[._])' ||
true
```

Only example environment files should appear.

## Scope and Limitations

This ETL is:

- A validated research-specific Excel-to-openEHR loader
- Configurable through `mapping.yaml`
- Configurable through environment overrides
- Intended for synthetic demonstration and approved research workflows
- Capable of running the current direct OMOP demographic synchronization workaround

It is not:

- A universal ETL for arbitrary Excel workbooks
- A replacement for complete semantic mapping validation
- A guarantee that every openEHR value is transformed by EOS
- A production secret-management system
- A general-purpose synchronization utility for arbitrary OMOP schema names

## Related Documentation

- [HAIDAL stack overview](../HAIDAL-stack/README.md)
- [Environment configuration](../HAIDAL-stack/docs/configuration.md)
- [Two-VM deployment architecture](../HAIDAL-stack/docs/two-vm-architecture.md)
- [ETL validation](../HAIDAL-stack/docs/etl-validation.md)
- [Mapping limitations](../HAIDAL-stack/docs/mapping-limitations.md)
- [EOS runtime notes](../HAIDAL-stack/docs/eos-runtime.md)