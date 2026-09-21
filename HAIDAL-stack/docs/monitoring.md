# HAIDAL Monitoring and Health-Check Guide

This page documents the minimum monitoring and health checks for the HAIDAL Docker Compose stack.

The goal is to make clear:

* which services should be monitored
* how to check whether they are healthy
* what failure looks like
* who should act on alerts
* which checks are local PoC checks and which are relevant for acceptance or production-like deployment

This page is a practical repository-level companion to the HAIDAL infrastructure requirements document.

## Monitoring Scope

Monitoring should cover both infrastructure health and application-level health.

The minimum monitoring areas are:

| Monitoring area   | Minimum check                                              |
| ----------------- | ---------------------------------------------------------- |
| VM / host         | Host up/down, CPU, RAM, disk usage                         |
| Docker            | Container running status, health status, restart count     |
| EHRbase API       | REST API responds                                          |
| EOS Tool          | Mapping API reachable when expected                        |
| OMOP DB           | Database accepts connections and `SELECT 1` succeeds       |
| EHRbase DB        | Database accepts connections and `SELECT 1` succeeds       |
| ATLAS/WebAPI      | WebAPI endpoint and ATLAS UI are reachable                 |
| Vantage6          | Node/server status and external connectivity, if enabled   |
| Reverse proxy/TLS | HTTPS route works and certificate is valid                 |
| ETL/EOS jobs      | Import/conversion tasks complete and expected counts match |
| Backups           | Backup jobs complete and restore tests are recorded        |

## Two-VM Acceptance Health Checks

> **Public deployment placeholders:** `VM1_HOST`, `VM1_PRIVATE_IP`, `VM2_HOST`, `VM2_PRIVATE_IP`, and `HAIDAL_DNS_HOST` represent deployment-specific values. Obtain the real values from the protected deployment configuration.

Use the repository-level startup scripts for normal deployment readiness checks:

```bash
./HAIDAL-stack/scripts/up-vm2.sh
./HAIDAL-stack/scripts/up-vm1.sh
```

The scripts validate the selected environment file, Compose model, required endpoints, and cross-VM connectivity. The checks below are for continued monitoring and evidence collection.

### VM2 Core Services

From `HAIDAL-stack/setup` on VM2:

```bash
docker compose --env-file env/vm2.env -f compose.vm2.yaml ps
docker compose --env-file env/vm2.env -f compose.vm2.yaml logs --no-color --tail=100 haidal-cdm ohdsi-webapi ohdsi-atlas traefik haidal-nginx
ss -ltn | grep -E '(:443|:5436)[[:space:]]'
```

Expected:

- all five default VM2 services are running;
- healthy services do not remain in `starting` or `unhealthy`;
- VM2 listens on the configured private bindings for `443` and `5436`;
- Traefik, WebAPI, and ATLAS do not have direct host-published ports.

From a UM VPN-connected monitoring client:

```bash
curl -sS -o /dev/null -w 'ATLAS HTTP %{http_code}
' 'https://HAIDAL_DNS_HOST/atlas/'
curl -fsS 'https://HAIDAL_DNS_HOST/WebAPI/info'
```

The final certificate check must succeed without `curl -k`.

### VM1 Core Services

From `HAIDAL-stack/setup` on VM1:

```bash
docker compose --env-file env/vm1.env -f compose.vm1.yaml ps
docker compose --env-file env/vm1.env -f compose.vm1.yaml logs --no-color --tail=100 ehrdb ehrbase eos-tool
ss -ltn | grep -E ':8080[[:space:]]'
```

Expected:

- `ehrdb`, `ehrbase`, and `eos-tool` are running;
- EHRbase listens on the configured VM1 interface at port `8080`;
- EOS port `8081` is not published on the host;
- EOS logs contain no persistent OMOP connection or authentication errors.

Check VM1-to-VM2 PostgreSQL connectivity:

```bash
timeout 5 bash -c 'cat < /dev/null > /dev/tcp/VM2_HOST/5436' && echo 'VM1 to VM2 TCP 5436 passed'
```

Replace `VM2_HOST` with the VM2 address configured through `OMOP_DB_HOST`.

### Controlled VM1 Jobs

After running `run-vm1-pipeline.sh`, inspect the one-off services:

```bash
docker compose --env-file env/vm1.env -f compose.vm1.yaml --profile pipeline ps -a
docker compose --env-file env/vm1.env -f compose.vm1.yaml --profile pipeline logs --no-color --tail=250 ibd-etl api-seeder omop-postfix
```

Expected:

- all three jobs exit with code `0`;
- no job remains unexpectedly running;
- the jobs do not restart after a VM reboot.

A successful container exit is not sufficient by itself. Validate EHRbase and OMOP data using the ETL validation guide.

### Two-VM Alert Conditions

| Check | Alert condition |
|---|---|
| VM2 OMOP database | Unhealthy, restarting, storage errors, or port `5436` unavailable from VM1 |
| VM2 HTTPS endpoint | Certificate failure, connection failure, repeated `5xx`, or wrong hostname |
| WebAPI | `/WebAPI/info` fails or WebAPI cannot access OMOP |
| ATLAS | `/atlas/` cannot load through HTTPS |
| VM1 EHRbase | API unavailable, authentication failures, or database errors |
| VM1 EOS | Repeated OMOP connection failures or transformation errors |
| VM1 pipeline | Any controlled job exits non-zero |
| Docker volumes | Unexpected absence, low disk space, or mount errors |
| Published ports | Any port appears outside the approved exposure matrix |

See [Operations, backup, restore, and reset](operations.md) for deployment order, failure recovery, rollback, and the acceptance evidence checklist.

## Local PoC Health Checks

Run these checks from `HAIDAL-stack/setup`.

### 1. Docker Container Status

```bash
docker compose --env-file .env ps
```

Expected:

* required services are `Up`
* database services are `healthy` where health checks are defined
* task containers may show `Exited (0)` after successful completion
* no required service should be restarting repeatedly

Useful focused check:

```bash
docker compose --env-file .env ps ehrbase ehrdb haidal-cdm eos-tool ohdsi-webapi ohdsi-atlas
```

### 2. EHRbase API Check

From the host machine:

```bash
curl --head http://127.0.0.1:8080/ehrbase/ # gitleaks:allow
```

Template endpoint check:

```bash
curl -s -u myuser:change-me \
  http://127.0.0.1:8080/ehrbase/rest/openehr/v1/definition/template/adl1.4 | jq
```

Expected:

* EHRbase responds
* authentication works
* uploaded templates are returned after ETL

### 3. EHRbase Validation Script

From `IBD_ETL`:

```bash
./run_aql_checks.sh
```

Expected successful result:

```text
Failures : 0
Warnings : 0
RESULT   : PASS
```

This validates:

* EHRbase reachability
* uploaded OPT templates
* EHR count
* subject mapping count
* subject namespace
* composition count
* composition template distribution

### 4. OMOP Database Health Check

From `HAIDAL-stack/setup`:

```bash
docker compose --env-file .env exec haidal-cdm \
  psql -U postgres -d haidal -c "SELECT 1;"
```

Expected:

```text
 ?column?
----------
        1
```

List OMOP tables:

```bash
docker compose --env-file .env exec haidal-cdm \
  psql -U postgres -d haidal -c '\dt omop.*'
```

Note: `\dt` without a schema may show no relations because HAIDAL OMOP tables are stored under the `omop` schema.

### 5. OMOP Validation Script

From `HAIDAL-stack`:

```bash
./scripts/run_ibd_omop_checks.sh
```

Expected successful result:

```text
Failures : 0
Warnings : 0
RESULT   : PASS
```

This validates:

* OMOP database reachability
* OMOP schema/table availability
* key OMOP table counts
* basic person/visit/condition data quality checks

### 6. ATLAS and WebAPI Route Checks

From the host machine:

```bash
curl --head http://127.0.0.1:8085/atlas/
curl --head http://127.0.0.1:8085/WebAPI/
```

Expected:

* ATLAS route responds through Traefik
* WebAPI route responds through Traefik
* no repeated `404`, `502`, or `5xx` errors

### 7. EOS Tool Check

From the host machine:

```bash
curl --head http://127.0.0.1:8081
```

The EOS root path may not return a meaningful browser page. For EOS, container status, logs, and downstream OMOP validation are more useful than the root URL alone.

Check logs:

```bash
docker compose --env-file .env logs --tail=120 eos-tool
```

Expected:

* container is not restarting repeatedly
* EOS can connect to EHRbase and OMOP
* API seeding/conversion steps do not fail

### 8. Backup and Volume Checks

Check OMOP persistent volume:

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

Check Docker volumes:

```bash
docker volume ls | grep -E 'omop-pgdata|ehrdb-pgdata|v6-postgres-data'
```

## Port Binding Check

Internal services should not bind to `0.0.0.0` during local PoC hardening.

Check exposed ports with:

```bash
docker compose --env-file .env ps
docker port ehrbase 8080
docker port eos-tool 8081
docker port haidal-cdm 5432
docker port ehrdb 5432
```

## Monitoring Matrix

| Area               | Check command / method                             | Healthy condition                                 | Alert condition                                                 |
| ------------------ | -------------------------------------------------- | ------------------------------------------------- | --------------------------------------------------------------- |
| VM / host          | host monitoring                                    | Host reachable; CPU/RAM/disk within agreed limits | Host unreachable; high CPU/RAM; disk above agreed threshold     |
| Docker             | `docker compose --env-file .env ps`                | Required services are running; DBs healthy        | Required container stopped, unhealthy, or restarting repeatedly |
| EHRbase API        | `curl --head http://127.0.0.1:8080/ehrbase/`           | API responds                                      | No response, connection reset, repeated 5xx                     |
| EHRbase DB         | `psql SELECT 1` in `ehrdb`                         | Query succeeds                                    | Connection failure                                              |
| OMOP DB            | `psql SELECT 1` in `haidal-cdm`                    | Query succeeds                                    | Connection failure                                              |
| EOS Tool           | `docker compose logs eos-tool`; route/API check    | Container stable; no conversion failure           | Container restarting; task cannot be triggered                  |
| ATLAS              | `curl --head http://127.0.0.1:8085/atlas/`             | UI route responds                                 | No response, 404, 502, 5xx                                      |
| WebAPI             | `curl --head http://127.0.0.1:8085/WebAPI/`            | API route responds                                | No response, 404, 502, 5xx                                      |
| ETL/AQL validation | `../IBD_ETL/run_aql_checks.sh`                     | `RESULT : PASS`                                   | Script fails, zero records, unexpected counts                   |
| OMOP validation    | `./scripts/run_ibd_omop_checks.sh`                 | `RESULT : PASS`                                   | Script fails, empty tables, unexpected counts                   |
| Reverse proxy/TLS  | External HTTPS check in acceptance/prod            | HTTPS works; certificate valid                    | TLS error, 502/504, certificate near expiry                     |
| Backups            | Infrastructure backup status / restore-test record | Backup completed; restore test recorded           | Backup failure or no successful restore test                    |
| Vantage6           | Vantage6 logs/status, if enabled                   | Node/server online and connected                  | Node offline or cannot reach central server                     |

## Alert Ownership

Alert ownership must be confirmed before acceptance or production-like deployment.

Suggested split:

| Alert type                               | Suggested owner                                                                                                        |
| ---------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| VM down, CPU/RAM/disk, OS patching       | Host Institution infrastructure team                                                                                   |
| Docker daemon or host-level Docker issue | Host Institution infrastructure team                                                                                   |
| Reverse proxy/TLS/certificate issue      | Host Institution infrastructure team, with HAIDAL support if route-specific                                            |
| EHRbase API or EHRbase DB issue          | HAIDAL/DataHub support, with Host Institution if infrastructure-related                                                |
| OMOP DB issue                            | HAIDAL/DataHub support, with Host Institution if storage/backup-related                                                |
| EOS mapping/API issue                    | HAIDAL/DataHub support                                                                                                 |
| ETL validation failure                   | HAIDAL/DataHub support and research/data team                                                                          |
| OMOP validation failure                  | HAIDAL/DataHub support and research/data team                                                                          |
| ATLAS/WebAPI issue                       | HAIDAL/DataHub support, with Host Institution if proxy/network-related                                                 |
| Backup failure                           | Host Institution infrastructure team                                                                                   |
| Restore validation failure               | Host Institution infrastructure team + HAIDAL/DataHub                                                                  |
| Vantage6 connectivity issue              | Project owner / Vantage6 infrastructure provider / Host Institution / HAIDAL support, depending on final Vantage6 role |

For handover, replace these placeholders with named teams, mailboxes, or ticket queues.

## Local Troubleshooting Commands

### Check all services

```bash
cd HAIDAL-stack/setup
docker compose --env-file .env ps
```

### Follow logs for a service

```bash
docker compose --env-file .env logs -f <service-name>
```

Examples:

```bash
docker compose --env-file .env logs -f ehrbase
docker compose --env-file .env logs -f ehrdb
docker compose --env-file .env logs -f haidal-cdm
docker compose --env-file .env logs -f eos-tool
docker compose --env-file .env logs -f ohdsi-webapi
```

### Check restarting containers

```bash
docker compose --env-file .env ps | grep -i restart
```

### Check unhealthy containers

```bash
docker ps --filter "health=unhealthy"
```

### Check disk usage

```bash
df -h
docker system df
```

### Check Docker volumes

```bash
docker volume ls
```

## Acceptance / Production-Like Notes

For acceptance or production-like deployment:

* monitoring should use Host Institution-approved infrastructure tooling where possible
* UM VPN access is limited to VM2 HTTPS `443` and VM1 EHRbase `8080`; VM2 PostgreSQL `5436` accepts connections from VM1 only
* databases, RabbitMQ, EHRbase, EOS, and internal application ports should remain internal, VPN-only, or restricted
* TLS certificate expiry must be monitored
* backup completion and restore-test status must be monitored
* alert recipients must be agreed before handover
* monitoring responsibilities should distinguish infrastructure alerts from application/ETL alerts
* for local PoC, the Traefik dashboard/API may be available at `http://127.0.0.1:8086`. This is for local troubleshooting only. Before acceptance or production-like deployment, the dashboard must be disabled, secured, or restricted to an approved admin route.

## Handover Checklist for Monitoring

Before engineering handover, the following monitoring responsibilities should be confirmed with the Host Institution and the HAIDAL/DataHub team.

| Item                                    | Proposed default                                                                                   | Status                                |
| --------------------------------------- | -------------------------------------------------------------------------------------------------- | ------------------------------------- |
| VM/host monitoring                      | Host Institution infrastructure monitoring                                                         | To be confirmed with Host Institution |
| Docker/container monitoring             | Host Institution infrastructure monitoring, with HAIDAL support for application interpretation     | To be confirmed with Host Institution |
| EHRbase API check                       | HAIDAL/DataHub defines check; Host Institution monitors infrastructure route                       | Proposed                              |
| OMOP DB check                           | HAIDAL/DataHub defines check; Host Institution monitors database/VM availability                   | Proposed                              |
| EHRbase DB check                        | HAIDAL/DataHub defines check; Host Institution monitors database/VM availability                   | Proposed                              |
| ATLAS/WebAPI route check                | HAIDAL/DataHub defines application check; Host Institution monitors proxy/network route            | Proposed                              |
| EOS/job monitoring                      | HAIDAL/DataHub support                                                                             | Proposed                              |
| Backup monitoring                       | Host Institution infrastructure team                                                               | To be confirmed with Host Institution |
| TLS/certificate monitoring              | Host Institution infrastructure team                                                               | To be confirmed with Host Institution |
| Alert recipients assigned               | Shared support mailbox or named Host Institution + HAIDAL/DataHub contacts                         | To be confirmed                       |
| Application vs infrastructure ownership | Host Institution for infrastructure; HAIDAL/DataHub for application/ETL validation                 | Proposed                              |
| Restore-test reporting                  | Host Institution performs/records restore test; HAIDAL/DataHub validates application after restore | To be confirmed                       |
