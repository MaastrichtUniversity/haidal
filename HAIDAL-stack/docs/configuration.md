# HAIDAL Environment Configuration

This page explains environment configuration for both the existing single-host HAIDAL Proof-of-Concept and the implemented initial two-VM acceptance deployment bundle.

Real environment files and deployment credentials must never be committed. Version-controlled `.env.example` files document the required variables using local demo values or clearly marked placeholders.

## Environment Files

| Deployment or use | Example file committed to Git | Real file excluded from Git | Compose file |
|---|---|---|---|
| Local all-in-one PoC | `HAIDAL-stack/setup/.env.example` | `HAIDAL-stack/setup/.env` | `setup/compose.yaml` |
| VM1 — openEHR / ETL | `HAIDAL-stack/setup/env/vm1.env.example` | `HAIDAL-stack/setup/env/vm1.env` | `setup/compose.vm1.yaml` |
| VM2 — OMOP / analytics | `HAIDAL-stack/setup/env/vm2.env.example` | `HAIDAL-stack/setup/env/vm2.env` | `setup/compose.vm2.yaml` |
| Standalone ETL helpers | `IBD_ETL/.env.example` | `IBD_ETL/.env` | Not applicable |

The existing `setup/compose.yaml` and `setup/.env.example` remain the validated local PoC baseline.

The VM1 and VM2 example files define the configuration contract for the split deployment. The corresponding Compose files and repository-level workflow scripts are included in the checkout.

## Creating Environment Files

### Local all-in-one PoC

From the repository root:

```bash
cd HAIDAL-stack/setup
cp .env.example .env
```

Review `.env` before starting the stack:

```bash
docker compose \
  --env-file .env \
  -f compose.yaml \
  config --quiet
```

Start the local PoC with the existing helper:

```bash
./up-haidal.sh
```

### VM1 — openEHR / ETL

On VM1:

```bash
cd HAIDAL-stack/setup
cp env/vm1.env.example env/vm1.env
chmod 600 env/vm1.env
```

Replace every `CHANGE_ME` value and configure:

- the VM1 private bind address for EHRbase;
- the VM2 private hostname or IP;
- EHRbase credentials;
- EHRbase PostgreSQL credentials;
- OMOP credentials that match VM2.

After replacing all required values, start the VM1 core services from the repository root:

```bash
./HAIDAL-stack/scripts/up-vm1.sh
```

This starts EHRbase and EOS but does not automatically run the one-off ETL pipeline.

### VM2 — OMOP / analytics

On VM2:

```bash
cd HAIDAL-stack/setup
cp env/vm2.env.example env/vm2.env
chmod 600 env/vm2.env
```

Replace every `CHANGE_ME` value and configure:

- the VM2 private bind address for HTTPS;
- the VM2 private bind address for OMOP PostgreSQL;
- the ATLAS/WebAPI DNS hostname;
- TLS certificate and private-key paths;
- OMOP credentials that match VM1.

Before starting VM2, confirm that the configured TLS certificate and private-key paths exist and are readable. Then run from the repository root:

```bash
./HAIDAL-stack/scripts/up-vm2.sh
```

## Security Rules

Never commit these files:

```text
HAIDAL-stack/setup/.env
HAIDAL-stack/setup/env/vm1.env
HAIDAL-stack/setup/env/vm2.env
IBD_ETL/.env
```

Only commit the corresponding example files:

```text
HAIDAL-stack/setup/.env.example
HAIDAL-stack/setup/env/vm1.env.example
HAIDAL-stack/setup/env/vm2.env.example
IBD_ETL/.env.example
```

Additional rules:

- Never put real passwords, access tokens, certificates, or private keys in an example file.
- The VM2 environment file contains certificate and private-key paths, not certificate or key contents.
- Do not paste resolved Compose configuration into tickets or documentation because it can contain expanded credentials.
- Restrict real environment files to the deployment account with `chmod 600`.
- Review `git status` and the staged diff before every configuration-related commit.
- Environment variables are the current deployment mechanism. A future production-hardening task may move sensitive values to Docker secrets or an approved secret-management service.

## Configuration Precedence

Docker Compose obtains interpolation values from the shell, an explicitly supplied `--env-file`, or the default project `.env` file. Shell values can override values in the selected environment file.

When invoking Docker Compose directly, always explicitly select both the intended environment file and Compose file. The repository-level workflow scripts apply this rule automatically:

```bash
docker compose \
  --env-file env/vm1.env \
  -f compose.vm1.yaml \
  up -d
```

An environment file provides values for Compose interpolation. It does not automatically inject every variable into every container. Each VM-specific Compose service must explicitly pass the variables it needs through its `environment` or `env_file` configuration.

See the [Docker Compose variable interpolation documentation](https://docs.docker.com/compose/how-tos/environment-variables/variable-interpolation/) for the complete precedence and interpolation rules.

### Workflow script environment-file selection

The deployment scripts locate the repository relative to their own file location, so they can be called from any working directory.

By default, the scripts use:

```text
HAIDAL-stack/setup/env/vm1.env
HAIDAL-stack/setup/env/vm2.env
```

Use an alternative real environment file without editing the scripts:

```bash
VM1_ENV_FILE=/absolute/path/vm1.env \
  ./HAIDAL-stack/scripts/up-vm1.sh

VM2_ENV_FILE=/absolute/path/vm2.env \
  ./HAIDAL-stack/scripts/up-vm2.sh
```

The same overrides apply to the controlled job scripts:

```bash
VM1_ENV_FILE=/absolute/path/vm1.env \
  ./HAIDAL-stack/scripts/run-vm1-pipeline.sh

VM2_ENV_FILE=/absolute/path/vm2.env \
  ./HAIDAL-stack/scripts/run-vm2-achilles.sh
```

The startup scripts reject missing environment files and unresolved `CHANGE_ME` assignments. VM2 startup also checks that the configured TLS certificate and key files exist.

### IBD ETL mapping precedence

`IBD_ETL/mapping.yaml` contains safe local PoC fallback connection values. `ibd_etl.py` applies deployment environment overrides after loading the YAML.

The effective precedence is:

```text
environment variable → mapping.yaml fallback
```

| Environment variable | Mapping destination or behavior |
|---|---|
| `EHRBASE_API_BASE_URL` | Overrides `ehrbase.base_url` directly |
| `EHRBASE_BASE_URL` | Used when `EHRBASE_API_BASE_URL` is absent; `/rest/openehr/v1` is appended when required |
| `EHRBASE_USER` | Overrides `ehrbase.auth.username` |
| `EHRBASE_BASIC_USER` | Username fallback when `EHRBASE_USER` is absent |
| `EHRBASE_PASSWORD` | Overrides `ehrbase.auth.password` |
| `EHRBASE_BASIC_PASS` | Password fallback when `EHRBASE_PASSWORD` is absent |
| `EHRBASE_SUBJECT_NAMESPACE` | Overrides `ehrbase.subject_namespace` |
| `OMOP_DB_HOST` | Overrides `omop.host` |
| `OMOP_DB_PORT` | Overrides `omop.port` and must be an integer from 1 to 65535 |
| `CDM_DB_NAME` | Overrides `omop.dbname` |
| `CDM_DB_USER` | Overrides `omop.user` |
| `CDM_DB_PASSWORD` | Overrides `omop.password` |
| `CDM_SCHEMA` | Sets the configured OMOP schema; the current direct synchronization accepts only `omop` |
| `OMOP_POSTGRES_DSN` | Complete DSN used directly by the demographic OMOP synchronization when supplied |

Do not put real acceptance or production credentials in `mapping.yaml`.

The direct demographic and drug synchronization currently contains SQL targeting `omop.*` tables. Therefore, `RUN_MODE=omop` rejects any `CDM_SCHEMA` value other than `omop`. The environment variable is retained so VM1 and VM2 configuration remain explicitly aligned.

## EHRbase URL Conventions

Different consumers require different URL levels.

The EHRbase context URL is used by shell helpers that append their own REST paths:

```env
EHRBASE_BASE_URL=http://ehrbase:8080/ehrbase
```

The Python ETL client uses the full openEHR REST API URL:

```env
EHRBASE_API_BASE_URL=${EHRBASE_BASE_URL}/rest/openehr/v1
```

From the local host, EHRbase is reached through the published port:

```text
http://127.0.0.1:8080/ehrbase
```

The Docker service name `ehrbase` is resolvable only inside the appropriate Docker network.

## Local PoC Configuration Notes

### Credential alignment

For the local demo, keep these pairs aligned:

```env
EHRBASE_BASIC_USER=myuser
EHRBASE_BASIC_PASS=change-me

EHRBASE_USER=myuser
EHRBASE_PASSWORD=change-me
```

`EHRBASE_BASIC_USER` and `EHRBASE_BASIC_PASS` are used by EHRbase, EOS, and containerized jobs. The compatibility names are used by standalone scripts, Postman requests, and ETL helpers.

Mismatched values can cause template upload or AQL validation to fail with `401 Unauthorized`.

### Broadsea host

For the current local Compose stack, use:

```env
BROADSEA_HOST=127.0.0.1
```

Do not use `localhost`. The value is used in the port binding:

```yaml
"${BROADSEA_HOST}:8085:80"
```

That position requires a bindable IP address.

The two-VM configuration separates the public ATLAS/WebAPI hostname from the private HTTPS bind address.

### OMOP and WebAPI compatibility values

The validated local PoC currently uses:

```env
CDM_DB_NAME=haidal
CDM_DB_USER=postgres
CDM_DB_PASSWORD=postgres
CDM_SCHEMA=omop
WEBAPI_DB_NAME=postgres
```

`WEBAPI_DB_NAME` must remain `postgres` for the current validated configuration. Do not change it to `webapi` without changing and revalidating the database layout.

The local postfix DSN uses the Docker-internal OMOP hostname and container port:

```env
OMOP_POSTGRES_DSN="host=haidal-cdm port=5432 dbname=${CDM_DB_NAME} user=${CDM_DB_USER} password=${CDM_DB_PASSWORD}"
```

## Two-VM Configuration Rules

### VM1 settings

| Variable | Purpose |
|---|---|
| `EHRBASE_BIND_ADDRESS` | VM1 private interface used for approved VPN access; example defaults to loopback |
| `EHRBASE_HOST_PORT` | EHRbase host port; approved value is `8080` |
| `EHRBASE_BASE_URL` | Internal EHRbase context URL used by VM1 jobs |
| `EHRBASE_API_BASE_URL` | Full REST API URL used by `ibd_etl.py` |
| `EHRBASE_SUBJECT_NAMESPACE` | Namespace used for EHR subject identifiers |
| `RUN_MODE` | ETL processing mode; the VM1 ingestion flow uses `ehr` |
| `IBD_EXCEL_HOST_PATH` | Approved input file on the VM1 host |
| `EXCEL_PATH` | Input path inside the ETL container |
| `OMOP_DB_HOST` | VM2 private hostname or IP; never use `haidal-cdm` across VMs |
| `OMOP_DB_PORT` | VM2 host port; approved value is `5436` |
| `CDM_DB_NAME`, `CDM_DB_USER`, `CDM_DB_PASSWORD` | Remote OMOP database identity and credentials |
| `OMOP_POSTGRES_DSN` | DSN assembled from the VM2 endpoint and CDM credentials |

The example uses `127.0.0.1` as the EHRbase bind address for safety. Replace it with VM1's approved private interface IP only when the VPN firewall route is ready.

### VM2 settings

| Variable | Purpose |
|---|---|
| `BROADSEA_HOST` | DNS hostname used for ATLAS, WebAPI, and reverse-proxy routing |
| `HTTPS_BIND_ADDRESS` | VM2 private interface used for VPN access; example defaults to loopback |
| `HTTPS_HOST_PORT` | Approved HTTPS host port; value is `443` |
| `TLS_CERT_HOST_PATH` | Absolute path to the approved TLS certificate |
| `TLS_KEY_HOST_PATH` | Absolute path to the approved TLS private key |
| `OMOP_BIND_ADDRESS` | VM2 private interface used for the VM1 database route; example defaults to loopback |
| `OMOP_HOST_PORT` | VM2 host port mapped to PostgreSQL container port `5432`; value is `5436` |
| `CDM_DB_NAME`, `CDM_DB_USER`, `CDM_DB_PASSWORD` | Local OMOP database identity and credentials |
| `CDM_SCHEMA` | OMOP schema; must remain `omop` for the current direct synchronization |
| `WEBAPI_DB_NAME` | WebAPI database name; validated value is `postgres` |

The loopback defaults prevent accidental network exposure. Replace them only with approved private interface addresses. Do not use `0.0.0.0` unless explicitly approved and protected by the required host firewall rules.

### Cross-VM alignment

The following values must match between the real `vm1.env` and `vm2.env` files:

```text
CDM_DB_NAME
CDM_DB_USER
CDM_DB_PASSWORD
CDM_SCHEMA
```

VM1 connects to the VM2 host endpoint:

```text
VM2 private hostname or IP:5436
```

VM2 maps that host endpoint to the OMOP PostgreSQL container:

```text
VM2 private interface:5436 → haidal-cdm:5432
```

No Docker network spans both VMs. The firewall permits only VM1 to VM2 TCP port `5436`.

The approved VPN routes are:

| Source | Destination | Purpose |
|---|---|---|
| UM VPN | VM1 TCP `8080` | EHRbase API |
| UM VPN | VM2 TCP `443` | ATLAS and WebAPI |
| VM1 | VM2 TCP `5436` | EOS and controlled demographic synchronization to OMOP |

EOS port `8081` remains internal to VM1.

### Existing PostgreSQL volumes

Changing a password in an environment file does not by itself guarantee that an already initialized PostgreSQL volume uses the new password.

When reusing an existing volume, verify the database credential separately. For a new VM2 deployment, configure the final matching credential before the OMOP volume is initialized.

Do not delete or recreate an existing volume merely to change a password without first following the backup and restore procedure.

## Vantage6 Configuration

The `V6_DB_*`, `V6_ADMIN_*`, RabbitMQ, Vantage6 server, and Vantage6 UI settings belong only to the legacy local experimental stack.

They are intentionally absent from `vm2.env.example`.

The target VM2 deployment will use a Vantage6 node connected to an approved central Vantage6 server. Node-specific variables will be documented after the central-server URL, organization identity, and node credentials are available.

## Validating Environment Files

### Check example-file syntax

```bash
grep -nEv \
  '^[[:space:]]*(#.*)?$|^[A-Za-z_][A-Za-z0-9_]*=.*$' \
  HAIDAL-stack/setup/env/vm1.env.example \
  HAIDAL-stack/setup/env/vm2.env.example \
  || true
```

Expected result: no output.

### Check for duplicate variables

```bash
for env_file in \
  HAIDAL-stack/setup/env/vm1.env.example \
  HAIDAL-stack/setup/env/vm2.env.example
do
  sed -nE \
    's/^([A-Za-z_][A-Za-z0-9_]*)=.*/\1/p' \
    "$env_file" |
  sort |
  uniq -d
done
```

Expected result: no output.

### Validate the local Compose model

From `HAIDAL-stack/setup`:

```bash
docker compose \
  --env-file .env \
  -f compose.yaml \
  config --quiet
```

### Validate the two-VM Compose models

Run these commands from `HAIDAL-stack/setup` after creating the real environment files:

```bash
docker compose \
  --env-file env/vm1.env \
  -f compose.vm1.yaml \
  config --quiet

docker compose \
  --env-file env/vm2.env \
  -f compose.vm2.yaml \
  config --quiet
```

Always use both `--env-file` and `-f`. A bare `docker compose up` from the `setup` directory selects the legacy local Compose stack.

### Validate the workflow scripts

Validate the Bash syntax without starting containers:

```bash
bash -n \
  HAIDAL-stack/scripts/up-vm1.sh \
  HAIDAL-stack/scripts/up-vm2.sh \
  HAIDAL-stack/scripts/run-vm1-pipeline.sh \
  HAIDAL-stack/scripts/run-vm2-achilles.sh
```

Expected result: no output and exit status `0`.

The startup scripts perform additional runtime checks, including environment-file validation, Compose-model validation, endpoint readiness, and required cross-VM connectivity.

## IBD Demo Input File

The default approved synthetic input file is:

```text
IBD_ETL/data/ibd_merge.xlsx
```

From `HAIDAL-stack/setup`, it is referenced as:

```text
../../IBD_ETL/data/ibd_merge.xlsx
```

Inside the ETL container, it is mounted as:

```text
/data/input.xlsx
```

To use another approved file with the local PoC:

```bash
IBD_EXCEL_HOST_PATH=/absolute/path/to/ibd_merge.xlsx ./up-haidal.sh
```

Only use approved synthetic data or data for which the required authorization is in place.

## OMOP Persistent Volume

The OMOP PostgreSQL data is stored in the named volume:

```text
omop-pgdata
```

The local PoC and future VM2 configuration must mount it at:

```text
/var/lib/postgresql/data
```

Inspect the volume without modifying it:

```bash
docker volume inspect omop-pgdata
```

Backup, restore, reset, and destructive volume operations are documented in [operations.md](operations.md).

## Secret Check Before Commit

Confirm that real environment files are not tracked:

```bash
git ls-files |
grep -E '(^|/)(\.env|vm1\.env|vm2\.env)$' ||
true
```

Expected result: no output.

Confirm the intended ignore rules:

```bash
git check-ignore -v \
  HAIDAL-stack/setup/.env \
  HAIDAL-stack/setup/env/vm1.env \
  HAIDAL-stack/setup/env/vm2.env \
  IBD_ETL/.env
```

Review all staged changes before committing:

```bash
git diff --cached --check
git --no-pager diff --cached
```

## Related Documentation

- [Two-VM deployment architecture](two-vm-architecture.md)
- [Service catalogue and ports](services-and-ports.md)
- [IBD demo](ibd-demo.md)
- [ETL validation](etl-validation.md)
- [EOS runtime](eos-runtime.md)
- [Mapping limitations](mapping-limitations.md)
- [Operations, backup, restore, and reset](operations.md)
- [Troubleshooting](troubleshooting.md)