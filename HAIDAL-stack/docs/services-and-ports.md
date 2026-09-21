# HAIDAL Service Catalogue and Ports

This page documents the services exposed by the HAIDAL Docker Compose stack, their local URLs, ports, purpose, credential source, and recommended exposure.

This page is intended for developers, evaluators, and support users running the local HAIDAL Proof-of-Concept stack.

For infrastructure handover and acceptance deployment, the infrastructure requirements document remains the authoritative source for firewall, VM, backup, monitoring, and production-readiness decisions.

## Design Principle

For the local Proof of Concept, several service ports are exposed to the host for testing and debugging.

For acceptance or production-like deployment, browser/API traffic should go through an HTTPS reverse proxy on port `443`. Databases, RabbitMQ, RStudio, EHRbase, EOS, and internal application ports should remain internal, VPN-only, or restricted to approved management routes.

## Two-VM Acceptance Service and Port Matrix

This matrix is authoritative for the initial two-VM acceptance deployment. The local service catalogue later in this document describes the separate all-in-one PoC and must not be used to determine acceptance firewall rules.

| Host | Service | Container port | Published host port | Allowed source | Exposure rule |
|---|---|---:|---:|---|---|
| VM1 | EHRbase PostgreSQL (`ehrdb`) | `5432` | None | VM1 Docker network only | Never exposed |
| VM1 | EHRbase (`ehrbase`) | `8080` | `8080` | UM VPN | Bind only to `EHRBASE_BIND_ADDRESS` |
| VM1 | EOS (`eos-tool`) | `8081` | None | VM1 Docker networks only | Never published on the host |
| VM1 | `ibd-etl` | None | None | Controlled local job | Runs only through the `pipeline` profile |
| VM1 | `api-seeder` | None | None | Controlled local job | Calls EOS through `eos-net` |
| VM1 | `omop-postfix` | None | None | VM1 to VM2 TCP `5436` | Runs only through the `pipeline` profile |
| VM2 | OMOP PostgreSQL (`haidal-cdm`) | `5432` | `5436` | VM1 only | Bind only to `OMOP_BIND_ADDRESS` |
| VM2 | Traefik (`traefik`) | `80` | None | VM2 Docker network only | Dashboard/API not published |
| VM2 | WebAPI (`ohdsi-webapi`) | Internal | None | nginx and Traefik only | Available externally only under `/WebAPI` |
| VM2 | ATLAS (`ohdsi-atlas`) | Internal | None | nginx and Traefik only | Available externally only under `/atlas` |
| VM2 | HTTPS nginx (`haidal-nginx`) | `443` | `443` | UM VPN | Bind only to `HTTPS_BIND_ADDRESS` |
| VM2 | Achilles (`achilles-runner`) | None | None | Controlled local job | Runs only through the `achilles` profile |

The approved firewall rules are:

```text
VM1 -> VM2 TCP 5436
UM VPN -> VM1 TCP 8080
UM VPN -> VM2 TCP 443
```

No Docker network spans both hosts. VM1 reaches OMOP using `OMOP_DB_HOST` and `OMOP_DB_PORT`, not the VM2 Docker service name.

The initial VM2 Compose deployment does not include a Vantage6 node. Its ports must not be opened until the separate node design and central-server configuration are approved.

The approved inter-VM endpoint remains VM1 to VM2 host TCP `5436`. Docker publishes VM2 port `5436` and translates it to PostgreSQL container port `5432`. VM1 must therefore connect to port `5436`; host port `5432` must not be published.

Docker performs destination NAT before packets reach some Docker firewall chains. Consequently, a rule in `DOCKER-USER` may need to match the translated destination port `5432`, even though clients connect to host port `5436`. This is a firewall implementation detail and does not change the approved network contract or justify exposing host port `5432`.

The firewall must continue to restrict this database route to the approved VM1 source address. VPN clients and other hosts must not receive direct access to the OMOP PostgreSQL port.

## Service Classification

| Classification    | Meaning                                         |
| ----------------- | ----------------------------------------------- |
| Required          | Needed for the core HAIDAL IBD demo             |
| Optional          | Useful but not required for the basic demo      |
| Internal          | Should not be accessed directly by normal users |
| Task-based        | One-shot job or pipeline step                   |
| Future/federation | Relevant when Vantage6/federation is enabled    |

## Local Service Catalogue

| Service                 | Compose/container name | Profile    | Classification                   | Local URL / host port                            | Internal port      | Purpose                                                                     | Credential source                                                              | Expected behavior                                                                   |                                     |
| ----------------------- | ---------------------- | ---------- | -------------------------------- | ------------------------------------------------ | ------------------ | --------------------------------------------------------------------------- | ------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------- | ----------------------------------- |
| Traefik                 | `traefik`              | `broadsea` | Required proxy                   | `http://127.0.0.1:8085`                          | `80`, `8080`       | Local reverse proxy for ATLAS, WebAPI, Broadsea content, and HADES routes   | Not applicable                                                                 | Routes `/atlas`, `/WebAPI`, `/broadsea`, and related Broadsea paths                 |                                     |
| Traefik dashboard/API   | `traefik`              | `broadsea` | Internal/admin only              | `http://127.0.0.1:8086` if enabled               | `8080`             | Traefik dashboard/API                                                       | Not applicable                                                                 | Must not be externally exposed in acceptance/production                             |                                     |
| Broadsea static content | `broadsea-content`     | `broadsea` | Optional/supporting UI           | Via Traefik path `/broadsea`                     | `80`               | Static Broadsea content served by nginx                                     | Not applicable                                                                 | Should be reachable through Traefik when Broadsea profile is enabled                |                                     |
| RStudio / HADES         | `broadsea-hades`       | `broadsea` | Optional                         | `http://127.0.0.1:8787`                          | `8787`, `6311`     | Optional analyst workspace for HADES/R workflows                            | Broadsea/RStudio configuration                                                 | Login page should appear if enabled; should be protected and restricted             |                                     |
| ATLAS                   | `ohdsi-atlas`          | `broadsea` | Required for OMOP UI             | `http://127.0.0.1:8085/atlas`                    | `80` via Traefik   | OHDSI browser UI for OMOP analysis                                          | Uses WebAPI; no direct DB credential for users                                 | ATLAS UI should load through Traefik                                                |                                     |
| WebAPI                  | `ohdsi-webapi`         | `broadsea` | Required for ATLAS               | `http://127.0.0.1:8085/WebAPI`                   | `8080` via Traefik | OHDSI backend API used by ATLAS                                             | CDM/WebAPI DB variables from `.env`                                            | WebAPI endpoint should respond through Traefik                                      |                                     |
| OMOP PostgreSQL         | `haidal-cdm`           | `broadsea` | Internal                         | `127.0.0.1:5436` if exposed                      | `5432`             | OMOP CDM PostgreSQL database                                                | `CDM_DB_NAME`, `CDM_DB_USER`, `CDM_DB_PASSWORD`                                | Used by WebAPI, EOS, Achilles, and related services; should not be publicly exposed |                                     |
| EHRbase PostgreSQL      | `ehrdb`                | `ehrbase`  | Internal                         | `127.0.0.1:5433` if exposed                      | `5432`             | PostgreSQL backend for EHRbase                                              | `EHRDB_*`, `EHRBASE_DB_*` variables                                            | Used by EHRbase; should not be publicly exposed                                     |                                     |
| EHRbase API             | `ehrbase`              | `ehrbase`  | Required                         | `http://127.0.0.1:8080/ehrbase`                  | `8080`             | openEHR REST API used by ETL and EOS                                        | `EHRBASE_BASIC_USER`, `EHRBASE_BASIC_PASS`, `EHRBASE_USER`, `EHRBASE_PASSWORD` | API should respond; template endpoint should list uploaded templates after ETL      |                                     |
| EOS Tool                | `eos-tool`             | `eos`      | Required for openEHR → OMOP flow | `http://127.0.0.1:8081`                          | `8081`             | openEHR-to-OMOP mapping/API service                                         | EHRbase and OMOP variables from `.env`                                         | May show default or Whitelabel response at root; mainly used internally             |                                     |
| Vantage6 RabbitMQ       | `v6-rabbitmq`          | `vantage6` | Internal/federation              | `http://127.0.0.1:15672` if enabled; AMQP `5672` | `15672`, `5672`    | RabbitMQ messaging for Vantage6                                             | Vantage6/RabbitMQ configuration                                                | Must not be public; only needed when Vantage6 profile is enabled                    |                                     |
| Vantage6 PostgreSQL     | `v6-postgres`          | `vantage6` | Internal/federation              | Not exposed in current design                    | `5432`             | PostgreSQL database for Vantage6 state/configuration                        | `V6_DB_NAME`, `V6_DB_USER`, `V6_DB_PASSWORD`                                   | Used only by Vantage6 components                                                    |                                     |
| Vantage6 Server         | `vantage6-server`      | `vantage6` | Future/federation                | `http://127.0.0.1:7601` if enabled               | `80`               | Vantage6 server component if hosted locally                                 | `V6_*` variables and `v6/server.yaml`                                          | Optional; final role must be confirmed before acceptance deployment                 |                                     |
| Vantage6 UI             | `vantage6-ui`          | `vantage6` | Future/federation                | `http://127.0.0.1:7600` if enabled               | `80`               | Vantage6 admin/browser UI                                                   | `V6_*` variables                                                               | Optional; only relevant when Vantage6 profile is enabled                            |                                     |
| Vantage6 init           | `v6-init`              | `vantage6` | Task-based/federation            | No browser URL                                   | Not applicable     | Initializes Vantage6 organization/admin configuration                       | `V6_ADMIN_USER`, `V6_ADMIN_PASS`, `V6_ADMIN_EMAIL`, `V6_ORG_NAME`              | Runs as an initialization task                                                      |                                     |
| IBD ETL                 | `ibd-etl`              | `etl`      | Task-based                       | required for demo data load                      | No browser URL     | Not applicable                                                              | Uploads openEHR templates and loads the synthetic IBD Excel file into EHRbase  | EHRbase variables; `IBD_EXCEL_HOST_PATH`; `EXCEL_PATH`                              | Runs once and exits after ingestion |
| API seeder              | `api-seeder`           | `eos`      | Task-based                       | No browser URL                                   | Not applicable     | Triggers EOS/API steps after ETL                                            | EHRbase/EOS/OMOP variables                                                     | Runs after EHRbase/OMOP services are available                                      |                                     |
| OMOP postfix            | `omop-postfix`         | `eos`      | Task-based/temporary             | No browser URL                                   | Not applicable     | Adds currently unmapped demographics into OMOP                              | `OMOP_POSTGRES_DSN` or equivalent DSN variable                                 | Temporary workaround until demographics are handled by formal mapping               |                                     |
| Achilles runner         | `achilles-runner`      | `eos`      | Optional task                    | No browser URL                                   | Not applicable     | Runs OMOP characterization/quality checks                                   | OMOP variables                                                                 | Optional after OMOP load                                                            |                                     |
| ATLAS restarter         | `atlas-restarter`      | `eos`      | Task-based/internal              | No browser URL                                   | Not applicable     | Restarts ATLAS/WebAPI-related containers after downstream changes if needed | Docker socket access                                                           | Internal helper task                                                                |                                     |

## Recommended Exposure

| Service group         | Local PoC exposure                | Acceptance / production-like recommendation    |
| --------------------- | --------------------------------- | ---------------------------------------------- |
| HTTPS reverse proxy   | Optional/local not always enabled | Preferred single external entry point on `443` |
| ATLAS/WebAPI          | `8085` via Traefik                | Expose through HTTPS reverse proxy             |
| EHRbase API           | `8080` for local testing          | Internal/VPN only                              |
| EOS Tool              | `8081` for local testing          | Internal only                                  |
| OMOP PostgreSQL       | `5436` for local/admin debugging  | Internal/admin only; never public              |
| EHRbase PostgreSQL    | `5433` for local/admin debugging  | Internal/admin only; never public              |
| RStudio/HADES         | `8787`, `6311` when enabled       | Internal/VPN only                              |
| Vantage6 Server/UI    | `7601`, `7600` when enabled       | Confirm node/server role before exposing       |
| RabbitMQ              | `15672`, `5672` when enabled      | Internal only; never public                    |
| Traefik dashboard/API | `8086` in local PoC               | Disable or secure before acceptance/production |

### Local-Only Port Binding

For local PoC use, selected service ports remain available from the host machine for testing, validation, DBeaver, curl, and Postman.

These ports must bind to `127.0.0.1`, not `0.0.0.0`:

| Service | Local binding |
|---|---|
| EHRbase API | `127.0.0.1:8080:8080` |
| EOS Tool | `127.0.0.1:8081:8081` |
| OMOP PostgreSQL | `127.0.0.1:5436:5432` |
| EHRbase PostgreSQL | `127.0.0.1:5433:5432` |
| RStudio/HADES | `127.0.0.1:8787:8787`, `127.0.0.1:6311:6311` |
| Traefik dashboard/API | `127.0.0.1:8086:8080` |

This keeps local developer access available while avoiding exposure on all host network interfaces.

## Local URL Checks

From the host machine:

```bash
curl --head http://127.0.0.1:8080/ehrbase/
curl --head http://127.0.0.1:8085/atlas/
curl --head http://127.0.0.1:8085/WebAPI/
```

For EHRbase template validation after ETL:

```bash
EHRBASE_AUTH="<EHRBASE_USERNAME>:<EHRBASE_PASSWORD>"
curl -s -u "$EHRBASE_AUTH" \
  http://127.0.0.1:8080/ehrbase/rest/openehr/v1/definition/template/adl1.4 | jq
```

List EHRs:

```bash
EHRBASE_AUTH="<EHRBASE_USERNAME>:<EHRBASE_PASSWORD>"
curl -s -u "$EHRBASE_AUTH" \
  -H "Content-Type: application/json" \
  -X POST \
  http://127.0.0.1:8080/ehrbase/rest/openehr/v1/query/aql \
  -d '{"q":"SELECT e/ehr_id/value FROM EHR e LIMIT 10"}' | jq
```

List compositions:

```bash
EHRBASE_AUTH="<EHRBASE_USERNAME>:<EHRBASE_PASSWORD>"
curl -s -u "$EHRBASE_AUTH" \
  -H "Content-Type: application/json" \
  -X POST \
  http://127.0.0.1:8080/ehrbase/rest/openehr/v1/query/aql \
  -d '{"q":"SELECT c/name/value, c/uid/value FROM COMPOSITION c LIMIT 20"}' | jq
```

## Host vs Docker Network URLs

Use host URLs when testing from the laptop/server shell or browser:

```text
http://127.0.0.1:8080/ehrbase
http://127.0.0.1:8085/atlas
http://127.0.0.1:8085/WebAPI
```

Use Docker service names only inside containers:

```text
http://ehrbase:8080/ehrbase
http://ohdsi-webapi:8080/WebAPI
```

Do not use `localhost` inside containers to refer to another container.

## Credential Notes

Do not place real credentials in this document.

For local demo usage, the EHRbase credentials in `.env` should remain aligned:

```env
EHRBASE_BASIC_USER=myuser
EHRBASE_BASIC_PASS=change-me

EHRBASE_USER=myuser
EHRBASE_PASSWORD=change-me
```

Some Docker Compose services use `EHRBASE_BASIC_USER` / `EHRBASE_BASIC_PASS`, while some standalone scripts and Postman requests use `EHRBASE_USER` / `EHRBASE_PASSWORD`.

If these values do not match, template upload or AQL checks may fail with `401 Unauthorized`.


### OMOP Database Persistence

The `haidal-cdm` service must use the named Docker volume `omop-pgdata` mounted at `/var/lib/postgresql/data`.

This prevents the OMOP database from depending on an anonymous Docker volume and supports clearer backup, restore, inspection, and handover.

## Notes and Known Follow-ups

* Vantage6 is optional and should be treated as a separate federation story unless federation is required for the current demo.
* RabbitMQ is only required when the Vantage6 profile is enabled.
* Traefik dashboard/API exposure must be reviewed before acceptance or production-like deployment.
* The Traefik dashboard/API is enabled only for local PoC troubleshooting and must be bound to `127.0.0.1:8086`. It must not be exposed externally in acceptance or production-like deployments.
* Database ports are useful for local debugging but must not be publicly exposed.
* RStudio/HADES is optional and should be restricted to internal/VPN access if enabled.
* EOS may not provide a meaningful browser UI at `/`; check logs and API behavior instead.
