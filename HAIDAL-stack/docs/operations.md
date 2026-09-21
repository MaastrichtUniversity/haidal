# HAIDAL Operations, Backup, Restore, and Reset Guide

This page documents deployment, validation, shutdown, failure recovery, backup, restore, and reset procedures for both the two-VM acceptance deployment and the local all-in-one HAIDAL Proof-of-Concept.

## Purpose

The HAIDAL stack contains persistent databases and Docker volumes. Some commands stop containers safely, while others delete volumes and database data.

Use this page before:

- resetting the stack
- rerunning ETL from scratch
- changing Docker images
- changing database volumes
- upgrading services
- handing the stack over to infrastructure engineers

## Two-VM Acceptance Deployment Runbook

> **Public deployment placeholders:** `VM1_HOST`, `VM1_PRIVATE_IP`, `VM2_HOST`, `VM2_PRIVATE_IP`, and `HAIDAL_DNS_HOST` represent deployment-specific values. Obtain the real values from the protected deployment configuration.

This section is the operational runbook for the initial split deployment:

- VM1 — `VM1_HOST` (`VM1_PRIVATE_IP`): EHRbase PostgreSQL, EHRbase, EOS, and controlled pipeline jobs.
- VM2 — `VM2_HOST` (`VM2_PRIVATE_IP`): OMOP PostgreSQL, WebAPI, ATLAS, Traefik, nginx, and optional Achilles.

The Vantage6 node is not included in the initial deployment bundle.

### Safety Rules

- Deploy VM2 before VM1.
- Stop VM1 before VM2.
- Never run bare `docker compose up` from `HAIDAL-stack/setup`.
- Never use the local PoC reset scripts on either acceptance VM.
- Never use `down -v` during normal deployment, shutdown, or troubleshooting.
- Do not commit `env/vm1.env`, `env/vm2.env`, TLS private keys, passwords, or resolved Compose output.
- Do not automatically rerun the VM1 pipeline after a partial failure. Confirm whether the failed stage already wrote data.
- Record the deployed Git commit before starting acceptance testing.

### Required Network and Endpoint Matrix

| Source | Destination | Port | Purpose |
|---|---|---:|---|
| VM1 | VM2 private interface | TCP `5436` | EOS and OMOP postfix access to PostgreSQL |
| UM VPN | VM1 approved interface | TCP `8080` | EHRbase API |
| UM VPN | VM2 approved interface | TCP `443` | HTTPS access to ATLAS and WebAPI |
| Any other source | Internal service ports | None | Must remain blocked |

EOS port `8081`, the EHRbase PostgreSQL port, Traefik, WebAPI container ports, and direct ATLAS container ports must not be published externally.

### 1. Common Preflight on Both VMs

Run from the repository root:

```bash
git status --short
git rev-parse --short HEAD
docker version --format '{{.Server.Version}}'
docker compose version
```

Expected:

- the working tree is clean;
- both VMs report the intended identical Git commit;
- the Docker daemon is reachable;
- Docker Compose v2 is installed.

Validate all two-VM scripts:

```bash
bash -n HAIDAL-stack/scripts/up-vm1.sh HAIDAL-stack/scripts/up-vm2.sh HAIDAL-stack/scripts/run-vm1-pipeline.sh HAIDAL-stack/scripts/run-vm2-achilles.sh
```

Confirm that real environment files are not tracked:

```bash
git ls-files HAIDAL-stack/setup/env/vm1.env HAIDAL-stack/setup/env/vm2.env
```

Expected result: no output.

Do not save or share the output of `docker compose config` without `--quiet`; rendered configuration can contain expanded credentials.

### 2. VM2 Preflight

On VM2:

```bash
cd HAIDAL-stack/setup
test -f env/vm2.env
chmod 600 env/vm2.env
grep -nE '^[A-Za-z_][A-Za-z0-9_]*=.*CHANGE_ME' env/vm2.env || true
docker compose --env-file env/vm2.env -f compose.vm2.yaml config --quiet
```

The placeholder check must produce no output.

Before startup, confirm:

- `BROADSEA_HOST` contains the approved DNS hostname;
- `HTTPS_BIND_ADDRESS` is the approved VM2 interface;
- `HTTPS_HOST_PORT` is `443`;
- the TLS certificate and key paths are absolute and readable;
- `OMOP_BIND_ADDRESS` is the VM2 private interface reachable from VM1;
- `OMOP_HOST_PORT` is `5436`;
- CDM credentials match the values that will be configured on VM1.

### 3. Deploy and Validate VM2

From the repository root on VM2:

```bash
./HAIDAL-stack/scripts/up-vm2.sh
```

Inspect service state:

```bash
cd HAIDAL-stack/setup
docker compose --env-file env/vm2.env -f compose.vm2.yaml ps
```

Expected default services:

```text
haidal-cdm
ohdsi-webapi
ohdsi-atlas
traefik
haidal-nginx
```

Inspect recent logs:

```bash
docker compose --env-file env/vm2.env -f compose.vm2.yaml logs --no-color --tail=100 haidal-cdm ohdsi-webapi ohdsi-atlas traefik haidal-nginx
```

Confirm only the approved ports are listening:

```bash
ss -ltn | grep -E '(:443|:5436)[[:space:]]'
```

From a UM VPN-connected client, replace `HAIDAL_DNS_HOST` and run:

```bash
curl -sS -o /dev/null -w 'ATLAS HTTP %{http_code}
' 'https://HAIDAL_DNS_HOST/atlas/'
curl -fsS 'https://HAIDAL_DNS_HOST/WebAPI/info'
```

Do not use `curl -k` for final acceptance evidence. The approved certificate chain must validate normally from the VPN client.

### 4. Verify VM1-to-VM2 Connectivity

On VM1, the startup script performs the required TCP check automatically.

For an additional manual check using the configured VM2 hostname or private address:

```bash
timeout 5 bash -c 'cat < /dev/null > /dev/tcp/VM2_HOST/5436' && echo 'VM1 to VM2 TCP 5436 passed'
```

Replace `VM2_HOST` with the VM2 address configured through `OMOP_DB_HOST`.

Failure here is a network, bind-address, DNS, or firewall problem. Do not start the VM1 pipeline until this connection succeeds.

### 5. VM1 Preflight

On VM1:

```bash
cd HAIDAL-stack/setup
test -f env/vm1.env
chmod 600 env/vm1.env
grep -nE '^[A-Za-z_][A-Za-z0-9_]*=.*CHANGE_ME' env/vm1.env || true
docker compose --env-file env/vm1.env -f compose.vm1.yaml config --quiet
```

The placeholder check must produce no output.

Confirm:

- the approved IBD input file exists;
- `EHRBASE_BIND_ADDRESS` uses the approved VM1 interface;
- `OMOP_DB_HOST` resolves to VM2;
- `OMOP_DB_PORT` is `5436`;
- `CDM_DB_NAME`, `CDM_DB_USER`, `CDM_DB_PASSWORD`, and `CDM_SCHEMA` match VM2;
- EHRbase API and database credentials contain real deployment values.

### 6. Deploy and Validate VM1 Core Services

From the repository root on VM1:

```bash
./HAIDAL-stack/scripts/up-vm1.sh
```

Inspect the core services:

```bash
cd HAIDAL-stack/setup
docker compose --env-file env/vm1.env -f compose.vm1.yaml ps
```

Expected default services:

```text
ehrdb
ehrbase
eos-tool
```

Inspect recent logs:

```bash
docker compose --env-file env/vm1.env -f compose.vm1.yaml logs --no-color --tail=100 ehrdb ehrbase eos-tool
```

Confirm EHRbase is listening on the approved interface:

```bash
ss -ltn | grep -E ':8080[[:space:]]'
```

From a UM VPN-connected client, test the authenticated template endpoint. Replace `EHRBASE_USER` if necessary; curl will request the password interactively:

```bash
curl -sS -o /dev/null -w 'EHRbase HTTP %{http_code}
' -u 'EHRBASE_USER' 'http://VM1_HOST:8080/ehrbase/rest/openehr/v1/definition/template/adl1.4'
```

An authenticated `200` response is expected.

EOS port `8081` must remain internal and must not appear as a host-published port.

### 7. Run the Controlled VM1 Pipeline

After both core deployments are healthy, run from the repository root on VM1:

```bash
./HAIDAL-stack/scripts/run-vm1-pipeline.sh
```

The script runs:

1. `ibd-etl`
2. `api-seeder`
3. `omop-postfix`

Inspect the final job states:

```bash
cd HAIDAL-stack/setup
docker compose --env-file env/vm1.env -f compose.vm1.yaml --profile pipeline ps -a
```

The three controlled jobs should finish successfully with exit code `0`.

Collect their logs:

```bash
docker compose --env-file env/vm1.env -f compose.vm1.yaml --profile pipeline logs --no-color --tail=250 ibd-etl api-seeder omop-postfix
```

If a stage fails, capture its logs before attempting any cleanup or retry.

### 8. Validate End-to-End Data Flow

Complete the checks in:

- [ETL validation](etl-validation.md)
- [Mapping limitations](mapping-limitations.md)
- [IBD demo](ibd-demo.md)

Acceptance evidence must demonstrate:

- templates exist in EHRbase;
- expected EHR and composition records exist;
- EOS completed without database-connection errors;
- expected OMOP rows exist;
- demographic postfix results are present where required;
- WebAPI can query the configured OMOP source;
- ATLAS loads through HTTPS;
- no unexpected service ports are published.

Expected synthetic counts must come from the validation guide and the approved test dataset. Do not treat a container’s `running` state alone as proof that the data flow succeeded.

### 9. Run Optional Achilles

Run Achilles on VM2 only after the OMOP data has been validated:

```bash
./HAIDAL-stack/scripts/run-vm2-achilles.sh
```

Restart WebAPI and ATLAS only when required:

```bash
./HAIDAL-stack/scripts/run-vm2-achilles.sh --restart-analytics
```

Achilles remains defined in `compose.vm2.yaml` under the `achilles` profile. The separate script makes execution explicit and prevents an expensive one-off job from running after every VM reboot.

### 10. Safe Two-VM Shutdown

Stop VM1 before VM2.

On VM1, from `HAIDAL-stack/setup`:

```bash
docker compose --env-file env/vm1.env -f compose.vm1.yaml --profile pipeline down
```

On VM2, from `HAIDAL-stack/setup`:

```bash
docker compose --env-file env/vm2.env -f compose.vm2.yaml --profile achilles down
```

These commands remove the deployment containers and networks but preserve named database volumes.

Do not add `-v` or `--volumes`.

### Failure Recovery

The core startup scripts are designed to be rerun after correcting environment, TLS, network, image, or readiness failures.

The complete VM1 pipeline is not guaranteed to be idempotent. A retry may create duplicate EHR or composition data if the earlier attempt wrote data before failing.

Before retrying the pipeline:

1. identify the failed stage;
2. save its logs;
3. determine whether it wrote EHRbase or OMOP data;
4. decide whether the stage can be safely rerun;
5. restore a backup or use an approved synthetic-data reset procedure if clean state is required.

Do not use the local PoC reset scripts as a shortcut on the acceptance VMs.

### Rollback Boundary

A code rollback must preserve the real environment files, TLS material, and named database volumes.

Recommended rollback sequence:

1. capture the current commit and container state;
2. save relevant logs;
3. create or verify database backups;
4. stop VM1 and then VM2 without `-v`;
5. deploy the approved previous commit;
6. validate both Compose models against the existing real environment files;
7. confirm database compatibility before starting services;
8. start VM2 and then VM1;
9. repeat endpoint and data validation.

A Git rollback does not roll back database contents or schema changes.

### Acceptance Evidence Checklist

- [ ] Same intended Git commit recorded on VM1 and VM2
- [ ] Real environment files exist, use mode `600`, and are ignored by Git
- [ ] No unresolved `CHANGE_ME` assignments
- [ ] HAIDAL DNS hostname resolves to the approved VM2 address before VPN HTTPS acceptance is signed off
- [ ] VM2 TLS certificate and hostname validated without `curl -k`
- [ ] VM1 to VM2 TCP `5436` validated
- [ ] VPN to VM1 TCP `8080` validated
- [ ] VPN to VM2 TCP `443` validated
- [ ] VM2 core services healthy
- [ ] VM1 core services healthy
- [ ] VM1 controlled jobs completed with exit code `0`
- [ ] EHRbase templates, EHRs, and compositions validated
- [ ] OMOP rows and demographic postfix output validated
- [ ] WebAPI source validated
- [ ] ATLAS loaded through HTTPS
- [ ] Published ports match the approved exposure matrix
- [ ] Relevant logs and validation results retained
- [ ] Backup and rollback procedures reviewed


### Initial Acceptance Validation Record — 2026-09-04

The final two-VM role assignment and acceptance path were validated as follows:

| Check | Validated result |
|---|---|
| VM1 role | `VM1_HOST` (`VM1_PRIVATE_IP`) runs EHRbase PostgreSQL, EHRbase, EOS, and the controlled pipeline |
| VM2 role | `VM2_HOST` (`VM2_PRIVATE_IP`) runs OMOP PostgreSQL, WebAPI, ATLAS, Traefik, nginx, and optional Achilles |
| HAIDAL DNS | `HAIDAL_DNS_HOST` resolves to `VM2_PRIVATE_IP` |
| VPN to VM2 | `/WebAPI/info`, `/WebAPI/source/sources`, and `/atlas/` returned HTTP `200` over trusted HTTPS |
| VPN to VM1 | The unauthenticated EHRbase template endpoint returned HTTP `401`, confirming reachability and enforced authentication |
| Cross-VM database route | VM1 reached VM2 TCP `5436`; Docker forwarded the published port to PostgreSQL container port `5432` |
| VM1 pipeline | `ibd-etl`, `api-seeder`, and `omop-postfix` all completed with exit code `0` |
| OMOP validation | `omop.person` contained 100 rows and `omop.ehr_to_person` contained 100 mappings |
| Clinical data | 133 visits, 100 conditions, 87 measurements, 90 observations, and 11 drug exposures were present |
| Achilles | Generation completed successfully with 2,441 `achilles_results` rows and 77 `achilles_results_dist` rows |

The core service and access checks were repeated after the final host-role assignment. Pipeline and Achilles data remained available through the persistent Docker volumes. This is point-in-time acceptance evidence and should be repeated after material deployment changes.

## Local PoC Safe Stop

To stop containers without deleting database volumes:

```bash
cd HAIDAL-stack/setup

docker compose \
  --profile broadsea \
  --profile ehrbase \
  --profile eos \
  --profile etl \
  down
```

This stops containers but keeps named Docker volumes such as:

```text
omop-pgdata
ehrdb-pgdata
v6-postgres-data
```

## Local PoC Destructive Reset

Do not use `down -v` unless you intentionally want to delete database volumes.

```bash
docker compose \
  --profile broadsea \
  --profile ehrbase \
  --profile eos \
  --profile etl \
  down -v
```

`down -v` deletes Docker volumes and can remove OMOP, EHRbase, and Vantage6 database data.

Use it only for local PoC reset scenarios with synthetic data.

## Important Volumes

| Volume | Service | Purpose | Backup relevance |
|---|---|---|---|
| `omop-pgdata` | `haidal-cdm` | OMOP CDM PostgreSQL data | Critical |
| `ehrdb-pgdata` | `ehrdb` | EHRbase PostgreSQL data | Critical |
| `v6-postgres-data` | `v6-postgres` | Vantage6 database state | Required if Vantage6 is used |
| `rstudio-home-data` | `broadsea-hades` | RStudio/HADES user workspace | Optional, depending on usage |
| `rstudio-tmp-data` | `broadsea-hades` | RStudio/HADES temporary data | Optional |

## Verify Mounted Volumes

Check OMOP volume:

```bash
docker inspect haidal-cdm --format '{{json .Mounts}}' | jq
```

Expected:

```text
Name: omop-pgdata
Destination: /var/lib/postgresql/data
```

Check EHRbase database volume:

```bash
docker inspect ehrdb --format '{{json .Mounts}}' | jq
```

Expected:

```text
Name: ehrdb-pgdata
Destination: /var/lib/postgresql/data/pgdata
```

## Local PoC Pre-change Backup

Before upgrades, image changes, destructive resets, or volume changes, create database dumps.

### OMOP Backup

From `HAIDAL-stack/setup`:

```bash
mkdir -p backups

docker compose --env-file .env exec -T haidal-cdm \
  pg_dump -U postgres -d haidal \
  > backups/omop_haidal_$(date +%Y%m%d_%H%M%S).sql
```

### EHRbase Backup

```bash
mkdir -p backups

docker compose --env-file .env exec -T ehrdb \
  pg_dump -U postgres -d ehrbase \
  > backups/ehrbase_$(date +%Y%m%d_%H%M%S).sql
```

## Local PoC Restore Examples

### Restore OMOP

Use only after confirming that restoring will not overwrite needed data.

```bash
cat backups/omop_haidal_YYYYMMDD_HHMMSS.sql | \
docker compose --env-file .env exec -T haidal-cdm \
  psql -U postgres -d haidal
```

### Restore EHRbase

```bash
cat backups/ehrbase_YYYYMMDD_HHMMSS.sql | \
docker compose --env-file .env exec -T ehrdb \
  psql -U postgres -d ehrbase
```

## Local PoC Validation After Restore or Reset

After restoring or rerunning the ETL/EOS flow, validate EHRbase and OMOP.

From `HAIDAL-stack`:

```bash
../IBD_ETL/run_aql_checks.sh
./scripts/run_ibd_omop_checks.sh
```

Expected result:

```text
RESULT   : PASS
```

## HAIDAL Helper Scripts

The repository contains two distinct groups of helper scripts:

| Location | Scope |
|---|---|
| `HAIDAL-stack/scripts/` | Two-VM startup, controlled pipeline, Achilles, and validation workflows |
| `HAIDAL-stack/setup/` | Legacy local all-in-one PoC startup, shutdown, and destructive reset workflows |

The remainder of this section documents the local PoC helpers. They must not be used to manage the two-VM acceptance deployment.

The local PoC scripts use the Compose project name:

```bash
COMPOSE_PROJECT_NAME=haidal
```

This helps scope Docker resources to the HAIDAL project.

## Local PoC Start Script

### `up-haidal.sh`

Use this script to start the local HAIDAL PoC stack.

From `HAIDAL-stack/setup`:

```bash
./up-haidal.sh
```

The script starts the main PoC profiles:

```text
broadsea
init
ehrbase
eos
etl
```

It also checks that the required synthetic IBD Excel file exists before starting the stack.

Default input file:

```text
../../IBD_ETL/data/ibd_merge.xlsx
```

To use a different Excel file:

```bash
IBD_EXCEL_HOST_PATH=/absolute/path/to/ibd_merge.xlsx ./up-haidal.sh
```

If the file is missing, the script exits with a clear error message.

## Local PoC Stop Script: Preserves Data

### `docker-down.sh`

Use this script when you want to stop the HAIDAL stack but keep database volumes and data.

From `HAIDAL-stack/setup`:

```bash
./docker-down.sh
```

This script runs:

```bash
docker compose --profile "*" down
```

This stops and removes containers and networks for the Compose project, but it does **not** remove Docker volumes.

Data volumes such as the following are preserved:

```text
omop-pgdata
ehrdb-pgdata
v6-postgres-data
```

Use this for normal shutdown.

## Reset Scripts: Destructive for HAIDAL Data

The reset scripts are intended for local PoC cleanup and rerun scenarios.

They are project-scoped and should not directly remove unrelated Docker projects, but they can delete HAIDAL volumes and therefore remove HAIDAL database data.

Do not use reset scripts in acceptance or production-like deployments unless a backup and restore plan has been confirmed.

## Project-Scoped Volume Reset

### `reset-haidal-project.sh`

This script is scoped to the HAIDAL Compose project, but it is **not data-safe**.

It removes:

```text
HAIDAL containers
HAIDAL networks
HAIDAL volumes
HAIDAL orphan containers
```

It does **not** remove Docker images.

Internally, it runs:

```bash
docker compose \
  --profile broadsea \
  --profile init \
  --profile ehrbase \
  --profile eos \
  --profile vantage6 \
  --profile etl \
  down -v --remove-orphans
```

Because it uses `down -v`, it deletes HAIDAL Docker volumes.

This can delete data from:

```text
omop-pgdata
ehrdb-pgdata
v6-postgres-data
```

Use only for synthetic PoC reset scenarios where the data can be recreated.

Run from `HAIDAL-stack/setup`:

```bash
./reset-haidal-project.sh
```

The script asks for confirmation:

```text
Type YES to continue:
```

## Deep Reset

### `reset-haidal-with-images.sh`

This is the most destructive local cleanup script.

It removes:

```text
HAIDAL containers
HAIDAL networks
HAIDAL volumes
HAIDAL orphan containers
Docker images referenced by the HAIDAL Compose config
Dangling images
Docker build cache
```

Use this only when you want a clean local rebuild/re-pull of the HAIDAL PoC stack.

Run from `HAIDAL-stack/setup`:

```bash
./reset-haidal-with-images.sh
```

The script asks for confirmation:

```text
Type YES to continue:
```

Because this script removes HAIDAL volumes and images, expect to rerun the full startup and ETL flow afterwards:

```bash
./up-haidal.sh
```

Then validate:

```bash
../scripts/run_ibd_omop_checks.sh
../../IBD_ETL/run_aql_checks.sh
```

## Local PoC Script Safety Summary

| Script | Removes containers | Removes networks | Removes volumes | Removes images | Data-safe? | Typical use |
|---|---:|---:|---:|---:|---|---|
| `up-haidal.sh` | No | No | No | No | Yes | Start HAIDAL stack |
| `docker-down.sh` | Yes | Yes | No | No | Yes | Normal shutdown |
| `reset-haidal-project.sh` | Yes | Yes | Yes | No | No | Local PoC reset while keeping images |
| `reset-haidal-with-images.sh` | Yes | Yes | Yes | Yes | No | Full local cleanup and image refresh |

## Local PoC Recommended Usage

For normal daily work:

```bash
./up-haidal.sh
./docker-down.sh
```

For rerunning the synthetic PoC from scratch:

```bash
./reset-haidal-project.sh
./up-haidal.sh
```

For full cleanup when images or Docker cache may be stale:

```bash
./reset-haidal-with-images.sh
./up-haidal.sh
```

Before using either reset script, create backups if the data should be preserved.

## What Must Be Backed Up for Handover

For acceptance or production-like deployment, the following must be included in the backup/restore plan:

| Item | Reason |
|---|---|
| OMOP PostgreSQL database | Analytical data used by ATLAS/WebAPI and OMOP validation |
| EHRbase PostgreSQL database | Source openEHR compositions and uploaded templates |
| Docker volumes | Persistent database/application state |
| Docker Compose files | Required to recreate the stack |
| `.env` and secret references | Required for service startup; must be stored securely |
| Reverse proxy/TLS configuration | Required for HTTPS access |
| ETL mappings and source file references | Required to reproduce data import |
| Logs | Needed for troubleshooting and audit/debugging |

## Notes

- Do not commit backup files to Git.
- Do not store real secrets in backup documentation.
- Store production secrets using the approved secret management process.
- For real or acceptance data, confirm RPO, RTO, retention, and restore testing with the infrastructure owner.
- For synthetic PoC testing, destructive reset is acceptable only when data can be recreated.