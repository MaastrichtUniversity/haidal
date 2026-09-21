# HAIDAL Docker Compose Stack

**openEHR (EHRbase) · IBD ETL · EOS · OMOP · ATLAS/WebAPI · Vantage6**

## Overview

This repository provides a Docker Compose-based HAIDAL stack for local development, evaluation, and Proof-of-Concept testing.

The existing single-host deployment demonstrates the following flow:

```text
Synthetic IBD Excel
        ↓
IBD ETL
        ↓
EHRbase / openEHR
        ↓
EOS
        ↓
OMOP CDM
        ↓
WebAPI / ATLAS
```

Optional federation components are available through the local experimental Vantage6 configuration.

The target two-VM acceptance deployment separates EHRbase, IBD ETL, and EOS on VM1 from OMOP, ATLAS/WebAPI, and a Vantage6 node on VM2.

See the [two-VM deployment architecture](docs/two-vm-architecture.md) for the target service placement, networking rules, migration matrix, and repository layout.

## Deployment Modes

| Mode | Example environment file | Real environment file | Compose file |
|---|---|---|---|
| Local all-in-one PoC | `setup/.env.example` | `setup/.env` | `setup/compose.yaml` |
| VM1 — openEHR / ETL | `setup/env/vm1.env.example` | `setup/env/vm1.env` | `setup/compose.vm1.yaml` |
| VM2 — OMOP / analytics | `setup/env/vm2.env.example` | `setup/env/vm2.env` | `setup/compose.vm2.yaml` |

The local all-in-one PoC is the currently validated runnable baseline.

The VM1 and VM2 Compose files, example environment files, and workflow scripts implement the initial split-deployment bundle. Static configuration checks have passed; the bundle still requires deployment-specific acceptance testing on the actual VMs before release.

## What This Repository Includes

| Component | Purpose | Two-VM target |
|---|---|---|
| EHRbase | openEHR clinical data repository | VM1 |
| EHRbase PostgreSQL | Persistent EHRbase database | VM1 |
| IBD ETL | Loads the approved synthetic IBD Excel dataset into EHRbase | VM1 controlled job |
| EOS | Transforms openEHR data into OMOP | VM1 |
| Demographic postfix | Temporary workaround for OMOP demographic fields not populated by EOS | VM1 controlled job |
| OMOP CDM | PostgreSQL database containing OMOP-formatted data | VM2 |
| WebAPI | OHDSI backend API | VM2 |
| ATLAS | OHDSI user interface | VM2 |
| HTTPS reverse proxy | VPN-accessible ATLAS/WebAPI endpoint | VM2 |
| Achilles | Optional OMOP characterization job | VM2 controlled job |
| RStudio / HADES | Optional local PoC analyst workspace | Not included initially |
| Vantage6 server/UI | Experimental local federation configuration | Not migrated as-is |
| Vantage6 node | Target federated-analysis component | VM2, configuration pending |
| RabbitMQ | Dependency of the legacy local Vantage6 server stack | Not migrated as-is |

## Prerequisites

### Local PoC

Recommended environment:

- Linux, with Ubuntu recommended
- Docker 24 or newer
- Docker Compose v2
- `jq` for readable validation output
- At least 8 GB RAM, with 16 GB recommended
- Required local ports available:

  - `8080` for EHRbase
  - `8081` for EOS
  - `8085` for ATLAS/WebAPI through Traefik
  - `8787` for RStudio
  - `5433` and `5436` for PostgreSQL services
  - `7600`, `7601`, and `15672` when the experimental Vantage6 profile is enabled

### Two-VM acceptance deployment

The initial two-VM acceptance deployment additionally requires:

- Docker and Docker Compose on both VMs
- A private network route from VM1 to VM2 TCP port `5436`
- UM VPN access to VM1 TCP port `8080`
- UM VPN access to VM2 TCP port `443`
- An approved DNS hostname and TLS certificate for ATLAS/WebAPI
- Real deployment environment files stored only on their respective VMs
- Long-running containers configured to recover after DevOps-managed VM reboots

No Docker network spans both VMs.

## Local PoC Quickstart

Run the following commands from the `HAIDAL-stack` directory.

### 1. Create the local environment file

```bash
cd setup
cp .env.example .env
```

Review `.env` before starting the stack.

The `.env.example` file contains local/demo values. The real `.env` file is ignored by Git and must not be committed.

This environment file belongs only to the local all-in-one PoC. Do not copy it to VM1 or VM2.

### 2. Confirm the synthetic IBD demo file exists

The local demo uses the approved synthetic Excel file:

```text
../IBD_ETL/data/ibd_merge.xlsx
```

From the `setup` directory, verify it with:

```bash
ls -l ../../IBD_ETL/data/ibd_merge.xlsx
```

Inside the ETL container, the file is mounted as:

```text
/data/input.xlsx
```

To use another approved Excel file:

```bash
IBD_EXCEL_HOST_PATH=/absolute/path/to/ibd_merge.xlsx ./up-haidal.sh
```

Only use approved synthetic data or data for which the required authorization is in place.

### 3. Start the local HAIDAL stack

From the `setup` directory:

```bash
./up-haidal.sh
```

This starts the required services and executes the controlled synthetic IBD workflow.

The command may finish after the long-running containers become healthy even when controlled ETL, EOS, postfix, or characterization jobs are still completing. Use the validation commands below to confirm workflow completion.

### 4. Check running containers and jobs

```bash
docker compose \
  --env-file .env \
  -f compose.yaml \
  ps -a
```

Use `ps -a` so completed one-off jobs are also visible.

### 5. Validate EHRbase access

From the host machine:

```bash
curl --head http://127.0.0.1:8080/ehrbase/
```

### 6. Validate ETL output in EHRbase

The following commands use the example local credentials. Change them if you changed the credentials in `.env`.

List uploaded templates:

```bash
EHRBASE_AUTH="<EHRBASE_USERNAME>:<EHRBASE_PASSWORD>"
curl -s -u "$EHRBASE_AUTH" \
  http://127.0.0.1:8080/ehrbase/rest/openehr/v1/definition/template/adl1.4 |
jq
```

List EHRs:

```bash
EHRBASE_AUTH="<EHRBASE_USERNAME>:<EHRBASE_PASSWORD>"
curl -s -u "$EHRBASE_AUTH" \
  -H "Content-Type: application/json" \
  -X POST \
  http://127.0.0.1:8080/ehrbase/rest/openehr/v1/query/aql \
  -d '{"q":"SELECT e/ehr_id/value FROM EHR e LIMIT 10"}' |
jq
```

List compositions:

```bash
EHRBASE_AUTH="<EHRBASE_USERNAME>:<EHRBASE_PASSWORD>"
curl -s -u "$EHRBASE_AUTH" \
  -H "Content-Type: application/json" \
  -X POST \
  http://127.0.0.1:8080/ehrbase/rest/openehr/v1/query/aql \
  -d '{"q":"SELECT c/name/value, c/uid/value FROM COMPOSITION c LIMIT 20"}' |
jq
```

See the [ETL validation guide](docs/etl-validation.md) for complete EHRbase, AQL, and OMOP checks.

### 7. Open ATLAS

Use:

```text
http://127.0.0.1:8085/atlas
```

In the local configuration, `127.0.0.1` is preferred over `localhost` because `BROADSEA_HOST` is used for both Docker port binding and Traefik routing.

## Two-VM Deployment Quickstart

The split deployment must be started in dependency order: VM2 first, followed by the VM1 core services and then the controlled VM1 pipeline.

| Stage | Host | Command |
|---|---|---|
| 1. OMOP and analytics | VM2 | `./HAIDAL-stack/scripts/up-vm2.sh` |
| 2. EHRbase and EOS | VM1 | `./HAIDAL-stack/scripts/up-vm1.sh` |
| 3. ETL, EOS trigger, and postfix | VM1 | `./HAIDAL-stack/scripts/run-vm1-pipeline.sh` |
| 4. Optional characterization | VM2 | `./HAIDAL-stack/scripts/run-vm2-achilles.sh` |

The committed `.env.example` files are templates only. They must not be used unchanged for a real deployment.

### 1. Prepare VM2

On VM2, create the ignored real environment file:

```bash
cd HAIDAL-stack/setup
cp env/vm2.env.example env/vm2.env
chmod 600 env/vm2.env
```

Open `env/vm2.env` in an editor and configure:

- `BROADSEA_HOST` with the approved ATLAS/WebAPI DNS hostname;
- `HTTPS_BIND_ADDRESS` with the approved VM2 private interface;
- `HTTPS_HOST_PORT=443`;
- `TLS_CERT_HOST_PATH` and `TLS_KEY_HOST_PATH` with absolute paths to readable TLS files;
- `OMOP_BIND_ADDRESS` with the private VM2 interface reachable from VM1;
- `OMOP_HOST_PORT=5436`;
- `CDM_DB_NAME`, `CDM_DB_USER`, `CDM_DB_PASSWORD`, and `CDM_SCHEMA`;
- the validated `WEBAPI_DB_NAME` value.

Confirm that no placeholder assignments remain:

```bash
grep -nE   '^[A-Za-z_][A-Za-z0-9_]*=.*CHANGE_ME'   env/vm2.env   || true
```

Expected result: no output.

Return to the repository root and start VM2:

```bash
./HAIDAL-stack/scripts/up-vm2.sh
```

The script validates the environment, Compose model, TLS files, WebAPI readiness, and ATLAS readiness.

### 2. Prepare VM1

On VM1, create the ignored real environment file:

```bash
cd HAIDAL-stack/setup
cp env/vm1.env.example env/vm1.env
chmod 600 env/vm1.env
```

Open `env/vm1.env` in an editor and configure:

- the approved VM1 bind address for EHRbase port `8080`;
- the VM2 private hostname or IP in `OMOP_DB_HOST`;
- `OMOP_DB_PORT=5436`;
- EHRbase API and database credentials;
- OMOP database credentials that exactly match VM2;
- the approved IBD input-file path;
- optional AQL validation settings.

Confirm that no placeholder assignments remain:

```bash
grep -nE   '^[A-Za-z_][A-Za-z0-9_]*=.*CHANGE_ME'   env/vm1.env   || true
```

Expected result: no output.

Before starting VM1, confirm this cross-VM alignment:

| VM1 setting | Required VM2 match |
|---|---|
| `OMOP_DB_HOST` | VM2 private hostname or IP |
| `OMOP_DB_PORT` | `OMOP_HOST_PORT`, normally `5436` |
| `CDM_DB_NAME` | `CDM_DB_NAME` |
| `CDM_DB_USER` | `CDM_DB_USER` |
| `CDM_DB_PASSWORD` | `CDM_DB_PASSWORD` |
| `CDM_SCHEMA` | `CDM_SCHEMA`, currently `omop` |

Return to the repository root and start the VM1 core services:

```bash
./HAIDAL-stack/scripts/up-vm1.sh
```

The script starts EHRbase first, validates its authenticated API, confirms that VM2 PostgreSQL is reachable, and then starts EOS.

It does not automatically run the ETL pipeline.

### 3. Run the controlled VM1 pipeline

After both core deployments are healthy, run on VM1:

```bash
./HAIDAL-stack/scripts/run-vm1-pipeline.sh
```

The script runs these one-off services in order:

1. `ibd-etl`
2. `api-seeder`
3. `omop-postfix`

The script checks each container’s completion status and stops if a stage fails.

Running jobs are never restarted automatically after a VM reboot.

### 4. Run optional Achilles characterization

After the OMOP data has been loaded and validated, run on VM2 only when Achilles output is required:

```bash
./HAIDAL-stack/scripts/run-vm2-achilles.sh
```

By default, this does not restart WebAPI or ATLAS.

If the analytics services must be restarted after successful characterization:

```bash
./HAIDAL-stack/scripts/run-vm2-achilles.sh --restart-analytics
```

This host-side operation replaces the old `atlas-restarter` container and avoids mounting the Docker socket into a helper container.

### 5. Direct Compose validation

The workflow scripts validate Compose automatically. For a manual configuration-only check, run from `HAIDAL-stack/setup`:

```bash
docker compose --env-file env/vm1.env -f compose.vm1.yaml config --quiet
docker compose --env-file env/vm2.env -f compose.vm2.yaml config --quiet
```

Do not run bare `docker compose up` on either VM. It would select the legacy local `compose.yaml`.

## Local Service URLs

These URLs apply only to the local all-in-one PoC.

| Service | Local URL | Notes |
|---|---|---|
| EHRbase | `http://127.0.0.1:8080/ehrbase` | openEHR API |
| ATLAS | `http://127.0.0.1:8085/atlas` | OHDSI UI |
| WebAPI | `http://127.0.0.1:8085/WebAPI` | OHDSI backend |
| RStudio / HADES | `http://127.0.0.1:8787` | Optional analyst workspace |
| EOS | `http://127.0.0.1:8081` | Internal transformation service; may display a default page |
| Vantage6 UI | `http://127.0.0.1:7600` | Experimental profile only |
| Vantage6 server | `http://127.0.0.1:7601` | Experimental profile only |
| RabbitMQ UI | `http://127.0.0.1:15672` | Experimental Vantage6 dependency |

In the target deployment, UM VPN users access:

| Host | Endpoint | Purpose |
|---|---|---|
| VM1 | TCP `8080` | EHRbase API |
| VM2 | HTTPS TCP `443` | ATLAS and WebAPI |

EOS port `8081` remains internal to VM1. OMOP port `5436` is accessible only from VM1.

## Important Configuration Notes

### Local credential alignment

For local demo usage, keep these credential pairs aligned:

```env
EHRBASE_BASIC_USER=myuser
EHRBASE_BASIC_PASS=change-me

EHRBASE_USER=myuser
EHRBASE_PASSWORD=change-me
```

EHRbase, EOS, and containerized jobs use `EHRBASE_BASIC_USER` and `EHRBASE_BASIC_PASS`. Standalone scripts, Postman requests, and ETL helpers may use the compatibility names.

Mismatched values can cause template uploads or AQL checks to fail with `401 Unauthorized`.

### Local OMOP and WebAPI values

The validated local PoC currently uses:

```env
CDM_DB_NAME=haidal
CDM_DB_USER=postgres
CDM_DB_PASSWORD=postgres
CDM_SCHEMA=omop
WEBAPI_DB_NAME=postgres
```

`WEBAPI_DB_NAME` must remain `postgres` for the current validated database layout.

Changing a PostgreSQL password in an environment file does not automatically update an already initialized database volume. When reusing an existing volume, verify the actual database credential separately.

### EHRbase URLs

Shell helpers use the EHRbase context URL:

```env
EHRBASE_BASE_URL=http://ehrbase:8080/ehrbase
```

The Python ETL client uses the complete openEHR REST API URL:

```env
EHRBASE_API_BASE_URL=${EHRBASE_BASE_URL}/rest/openehr/v1
```

From the local host, use:

```text
http://127.0.0.1:8080/ehrbase
```

The Docker hostname `ehrbase` is only resolvable inside the appropriate Docker network.

### IBD ETL environment overrides

`IBD_ETL/mapping.yaml` contains safe local PoC fallback connection values.

`ibd_etl.py` supports deployment overrides through environment variables. The effective precedence is:

```text
environment variable → mapping.yaml fallback
```

This allows VM1 to use the remote VM2 OMOP endpoint without placing real deployment credentials in `mapping.yaml`.

See the [configuration guide](docs/configuration.md) for the complete override mapping.

### Vantage6

The existing local Vantage6 server, UI, RabbitMQ, PostgreSQL, and initialization services are experimental and are not the target two-VM deployment.

The target is a Vantage6 node on VM2 connected to an approved central Vantage6 server. Node-specific configuration will be added when the central-server details and credentials are available.

## Validate Configuration

### Local PoC

From `HAIDAL-stack/setup`:

```bash
docker compose \
  --env-file .env \
  -f compose.yaml \
  config --quiet
```

### Two-VM configuration

Run these commands from `HAIDAL-stack/setup` using the real environment files:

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

### Confirm real environment files are not tracked

From the repository root:

```bash
git ls-files |
grep -E '(^|/)(\.env|vm1\.env|vm2\.env)$' ||
true
```

Expected result: no output.

Confirm the ignore rules:

```bash
git check-ignore -v \
  HAIDAL-stack/setup/.env \
  HAIDAL-stack/setup/env/vm1.env \
  HAIDAL-stack/setup/env/vm2.env \
  IBD_ETL/.env
```

Do not paste resolved Compose configuration into documentation or tickets because it can contain expanded credentials.

## Stopping and Cleanup

### Local PoC

From `HAIDAL-stack/setup`:

```bash
docker compose \
  --env-file .env \
  -f compose.yaml \
  down
```

This removes containers and networks but preserves named volumes unless a destructive volume option or reset script is used.

### Two-VM deployment

Stop each VM-specific deployment independently from `HAIDAL-stack/setup`.

VM1:

```bash
docker compose \
  --env-file env/vm1.env \
  -f compose.vm1.yaml \
  down
```

VM2:

```bash
docker compose \
  --env-file env/vm2.env \
  -f compose.vm2.yaml \
  down
```

Do not use destructive reset or volume-removal commands without confirming the exact target and completing the required backup procedure.

See [operations.md](docs/operations.md) for backup, restore, reset, and persistent-volume instructions.

## Documentation

Detailed documentation is available under `docs/`.

| Page | Purpose |
|---|---|
| [`docs/two-vm-architecture.md`](docs/two-vm-architecture.md) | Implemented two-VM service placement, networking rules, migration decisions, repository layout, and workflow commands |
| [`docs/configuration.md`](docs/configuration.md) | Environment files, variables, precedence, credentials, security, and validation |
| [`docs/services-and-ports.md`](docs/services-and-ports.md) | Service catalogue, ports, URLs, credential sources, and exposure recommendations |
| [`docs/docker-images.md`](docs/docker-images.md) | Container image versions, digest pinning, and update process |
| [`docs/ibd-demo.md`](docs/ibd-demo.md) | Approved IBD demo input, default paths, and override instructions |
| [`docs/etl-validation.md`](docs/etl-validation.md) | EHRbase, AQL, and OMOP validation checks and expected demo results |
| [`docs/eos-runtime.md`](docs/eos-runtime.md) | Pinned EOS image and runtime behavior |
| [`docs/mapping-limitations.md`](docs/mapping-limitations.md) | Known mapping limitations and demographic post-processing |
| [`docs/monitoring.md`](docs/monitoring.md) | Health checks, monitoring, alert conditions, and ownership |
| [`docs/operations.md`](docs/operations.md) | Safe stop, backup, restore, reset warnings, and volume checks |
| [`docs/troubleshooting.md`](docs/troubleshooting.md) | Common deployment and runtime problems |
| [`docs/handover-checklist.md`](docs/handover-checklist.md) | Engineering handover checklist |
| [`docs/release-notes-v0.8.md`](docs/release-notes-v0.8.md) | HAIDAL v0.8 synthetic IBD PoC release notes |

## Scope and Notes

The existing all-in-one stack is a Proof of Concept.

It supports:

- one-command local infrastructure deployment;
- a synthetic IBD ETL demonstration;
- openEHR-to-OMOP transformation testing;
- ATLAS/WebAPI validation;
- optional local Vantage6 experimentation.

The repository includes the initial two-VM Compose deployment bundle, environment templates, HTTPS proxy configuration, and controlled workflow scripts. Static validation has passed, but deployment-specific networking, TLS, persistence, and end-to-end acceptance tests must pass on the actual VMs before the bundle is considered released.

The ETL should not be described as a generic one-click process for every research dataset. A more accurate description is:

```text
One-command infrastructure deployment
+
configurable, validated, research-specific ETL
```

## Maintainers

**HAIDAL Project**

HAIDAL contributors