# HAIDAL Engineering Handover Checklist

This document provides the final engineering handover checklist for the HAIDAL synthetic IBD Proof of Concept.

It is intended for DevOps, evaluators, future developers, or technical reviewers who need to verify that the current HAIDAL PoC can be deployed, validated, operated, and handed over in a clear and reproducible way.

## 1. Purpose

The purpose of this checklist is to confirm that the HAIDAL PoC repository contains the required setup, configuration, validation, documentation, and operational notes for a reproducible local or engineering-style deployment.

This checklist does not replace the detailed documentation. Instead, it links the main checks together in one place.

> [!IMPORTANT]
> Most detailed service commands and port checks in this page describe the local all-in-one PoC. They must not be applied unchanged to the two-VM acceptance deployment.
>
> For the split deployment, use the [two-VM architecture](two-vm-architecture.md), [configuration guide](configuration.md), and the two-VM acceptance checklist in the [operations guide](operations.md). The authoritative acceptance exposure is VM1-to-VM2 TCP `5436`, UM VPN-to-VM1 TCP `8080`, and UM VPN-to-VM2 TCP `443`.

## 2. Scope of Current HAIDAL PoC

The current HAIDAL PoC demonstrates the following flow:

```text
Synthetic IBD Excel dataset
  -> IBD_ETL
  -> EHRbase / openEHR compositions
  -> EOS / OMOCL mapping
  -> OMOP CDM
  -> ATLAS / WebAPI
```

The core services are:

| Component | Purpose | Current status |
|---|---|---|
| IBD_ETL | Loads synthetic IBD Excel data into EHRbase/openEHR | In scope |
| EHRbase | openEHR repository | In scope |
| EOS | openEHR-to-OMOP transformation | In scope |
| OMOP CDM | OMOP PostgreSQL database | In scope |
| ATLAS/WebAPI | OHDSI cohort exploration layer | In scope |
| Achilles/HADES/RStudio | Optional profiling and exploration support | In scope / optional |
| Vantage6 | Federated analysis component | Parked for later phase |

## 3. Runtime Model

The current HAIDAL stack uses an image-based runtime model.

The Docker Compose stack uses pinned prebuilt Docker images. It does not build EOS or HAIDAL-CDM locally during normal PoC startup.

EOS is run from the pinned Docker image configured in:

```text
HAIDAL-stack/setup/compose.yaml
```

Example:

```yaml
image: ghcr.io/sevkohler/eos@sha256:e92baaa035fadb942c57dc7be30de117905ec451fa317d189fc322cc2c3bbd33
```

Local copied EOS Java source code, local OMOP vocabulary build folders, local DDL image-build folders, and old local image-build workflows are not required for the current HAIDAL PoC runtime.

If source-level EOS or HAIDAL-CDM image changes are needed in the future, they should be handled in a dedicated development workflow or upstream repository and then published as versioned Docker images.

Related document:

```text
HAIDAL-stack/docs/eos-runtime.md
```

## 4. Pre-Handover Repository Checks

Before handover, confirm the repository is clean and committed.

Run from the repository root:

```bash
git status
```

Expected result:

```text
nothing to commit, working tree clean
```

Check that local environment files are not tracked:

```bash
git ls-files HAIDAL-stack/setup/.env HAIDAL-stack/setup/.env_local IBD_ETL/.env
```

Expected result:

```text
No output
```

The following files may exist locally, but should remain untracked:

```text
HAIDAL-stack/setup/.env
HAIDAL-stack/setup/.env_local
IBD_ETL/.env
```

## 5. Environment and Configuration Checklist

The main environment example file is:

```text
HAIDAL-stack/setup/.env.example
```

The IBD_ETL environment example file is:

```text
IBD_ETL/.env.example
```

Checklist:

| Check | Expected result | Status |
|---|---|---|
| `.env.example` exists for the stack | `HAIDAL-stack/setup/.env.example` exists | To verify |
| `.env.example` is runnable for local PoC | Can be copied to `.env` and used locally | To verify |
| Real `.env` files are ignored | `.env` and `.env_local` are not tracked | To verify |
| Demo credentials are clearly documented | Demo-only, not production credentials | To verify |
| `BROADSEA_HOST` is valid for port binding | `127.0.0.1` for local PoC | To verify |

Create a local environment file:

```bash
cd HAIDAL-stack/setup
cp .env.example .env
```

Important:

```text
The demo values in .env.example are for local PoC use only.
They must not be used for acceptance, production, or shared deployments.
```

Related document:

```text
HAIDAL-stack/docs/configuration.md
```

## 6. Required Input Data Checklist

The current PoC requires the synthetic IBD Excel input file.

Expected default location:

```text
IBD_ETL/data/ibd_merge.xlsx
```

Default mount path from `HAIDAL-stack/setup`:

```text
../../IBD_ETL/data/ibd_merge.xlsx
```

Container path:

```text
/data/input.xlsx
```

Environment variable:

```text
IBD_EXCEL_HOST_PATH=../../IBD_ETL/data/ibd_merge.xlsx
```

Checklist:

| Check | Expected result | Status |
|---|---|---|
| Synthetic IBD Excel file exists | `IBD_ETL/data/ibd_merge.xlsx` | To verify |
| ETL mapping file exists | `IBD_ETL/mapping.yaml` | To verify |
| Required openEHR templates exist | `IBD_ETL/templates/opt/` | To verify |
| Compose mount points to correct Excel file | `IBD_EXCEL_HOST_PATH` is correct | To verify |

Check from repository root:

```bash
ls -lh IBD_ETL/data/ibd_merge.xlsx
ls -lh IBD_ETL/mapping.yaml
ls -lh IBD_ETL/templates/opt/
```

Related document:

```text
HAIDAL-stack/docs/ibd-demo.md
```

## 7. Docker Image and Runtime Checklist

The current PoC should use pinned Docker images rather than floating `latest` or `next` tags for core runtime services.

Checklist:

| Check | Expected result | Status |
|---|---|---|
| EOS image is pinned by digest | `ghcr.io/sevkohler/eos@sha256:...` | To verify |
| EHRbase image is pinned by digest | `ehrbase/ehrbase@sha256:...` | To verify |
| OMOP/CDM image is pinned by digest | `datahubmaastricht/haidal-cdm@sha256:...` | To verify |
| ATLAS/WebAPI images are pinned | `ohdsi/atlas@sha256:...`, `ohdsi/webapi@sha256:...` | To verify |
| Compose does not build EOS locally | No `build:` section for `eos-tool` | To verify |
| Local build assets are not required | Runtime uses prebuilt Docker images | To verify |

Check for local build usage:

```bash
grep -RIn "build:" HAIDAL-stack/setup/compose.yaml
```

Expected result for the current PoC:

```text
No local build section for EOS or HAIDAL-CDM runtime services
```

Check EOS image:

```bash
grep -n "eos-tool:" -A 20 HAIDAL-stack/setup/compose.yaml
```

Related document:

```text
HAIDAL-stack/docs/docker-images.md
HAIDAL-stack/docs/eos-runtime.md
```

## 8. Service and Port Checklist

The service and port documentation should clearly explain which services are local-only, internal, optional, or externally exposed.

Checklist:

| Check | Expected result | Status |
|---|---|---|
| Service catalogue exists | `docs/services-and-ports.md` | To verify |
| EHRbase host port is local-only | `127.0.0.1:8080:8080` | To verify |
| EOS host port is local-only | `127.0.0.1:8081:8081` | To verify |
| OMOP PostgreSQL host port is local-only | `127.0.0.1:5436:5432` | To verify |
| EHRbase PostgreSQL host port is local-only | `127.0.0.1:5433:5432` | To verify |
| Traefik dashboard is local-only | `127.0.0.1:8086:8080` | To verify |
| Vantage6 ports are documented as parked/future | Vantage6 section clearly marked | To verify |

Check port bindings:

```bash
cd HAIDAL-stack/setup

docker port ehrbase 8080
docker port eos-tool 8081
docker port haidal-cdm 5432
docker port ehrdb 5432
docker port traefik 8080
```

Expected pattern:

```text
127.0.0.1:<host-port>
```

Related document:

```text
HAIDAL-stack/docs/services-and-ports.md
```

## 9. Start-Up Checklist

Start the stack from:

```bash
cd HAIDAL-stack/setup
```

Start command:

```bash
./up-haidal.sh
```

Alternative manual Compose config validation:

```bash
docker compose --env-file .env config > /tmp/haidal-compose.yml
```

Check running services:

```bash
docker compose --env-file .env ps
```

Expected result:

```text
Required services are running or completed successfully.
Task containers such as ibd-etl, api-seeder, and omop-postfix may show as exited successfully after completion.
```

## 10. EHRbase / openEHR Validation Checklist

The EHRbase validation script is:

```text
IBD_ETL/run_aql_checks.sh
```

Run from `HAIDAL-stack`:

```bash
cd HAIDAL-stack
../IBD_ETL/run_aql_checks.sh
```

Expected synthetic IBD demo counts:

| Check | Expected count |
|---|---:|
| EHRs | 100 |
| Subject mappings | 100 |
| Total compositions | 133 |
| `generic_static_omop` compositions | 100 |
| `ibd_generic_clinical_omop` compositions | 11 |
| `ibd_specific_intake_visit_omop` compositions | 11 |
| `ibd_follow_up_omop` compositions | 11 |

Expected result:

```text
RESULT : PASS
```

Related document:

```text
HAIDAL-stack/docs/etl-validation.md
```

## 11. OMOP / CDM Validation Checklist

The OMOP validation script is:

```text
HAIDAL-stack/scripts/run_ibd_omop_checks.sh
```

Run from `HAIDAL-stack`:

```bash
cd HAIDAL-stack
./scripts/run_ibd_omop_checks.sh
```

Expected synthetic IBD demo counts:

| OMOP table | Expected count |
|---|---:|
| `omop.person` | 100 |
| `omop.observation` | 90 |
| `omop.condition_occurrence` | 100 |
| `omop.drug_exposure` | 11 |
| `omop.visit_occurrence` | 133 |

Expected result:

```text
RESULT : PASS
```

Warnings may still need review, especially if the script reports unknown or unmapped values such as:

```text
gender_concept_id = 0
```

This should be reviewed as a mapping/data-quality warning rather than an infrastructure failure.

Related document:

```text
HAIDAL-stack/docs/etl-validation.md
HAIDAL-stack/docs/mapping-limitations.md
```

## 12. Demographic Mapping Checklist

The current PoC populates OMOP `person` records for all 100 synthetic IBD subjects.

Important table:

```text
omop.person
```

Important fields:

```text
person_id
person_source_value
gender_concept_id
year_of_birth
month_of_birth
day_of_birth
```

Run from `HAIDAL-stack/setup`:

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

Expected result:

| Field | Expected count |
|---|---:|
| `person_count` | 100 |
| `person_source_value_count` | 100 |
| `year_of_birth_count` | 100 |
| `month_of_birth_count` | 100 |
| `day_of_birth_count` | 100 |
| `gender_concept_id_count` | 100 |

Known limitation:

```text
Part of the demographic completion is currently handled by the omop-postfix step after the main EOS mapping.
This is a documented PoC workaround.
The intended future improvement is to move demographic handling into the formal ETL/EOS mapping configuration.
```

Related document:

```text
HAIDAL-stack/docs/mapping-limitations.md
```

## 13. ATLAS / WebAPI Checklist

Default local ATLAS URL:

```text
http://127.0.0.1:8085/atlas
```

Default local WebAPI URL:

```text
http://127.0.0.1:8085/WebAPI
```

Check from host:

```bash
curl -I http://127.0.0.1:8085/atlas
curl -I http://127.0.0.1:8085/WebAPI
```

Checklist:

| Check | Expected result | Status |
|---|---|---|
| ATLAS route reachable | HTTP response from `/atlas` | To verify |
| WebAPI route reachable | HTTP response from `/WebAPI` | To verify |
| WebAPI configured for OMOP schema | `cdmDatabaseSchema = omop` | To verify |
| Achilles/HADES status documented | Optional/profiling support | To verify |

## 14. Backup, Restore, and Persistent Volume Checklist

The OMOP database must use a persistent Docker volume.

Expected OMOP volume:

```text
omop-pgdata
```

Check:

```bash
docker inspect haidal-cdm --format '{{ json .Mounts }}' | jq
```

Expected mount destination:

```text
/var/lib/postgresql/data
```

Checklist:

| Check | Expected result | Status |
|---|---|---|
| OMOP database uses named volume | `omop-pgdata` | To verify |
| EHRbase database uses persistent volume | EHRbase DB volume present | To verify |
| Backup instructions exist | `docs/operations.md` | To verify |
| Restore instructions exist | `docs/operations.md` | To verify |
| Destructive reset warning exists | `down -v` warning documented | To verify |

Important warning:

```text
docker compose down -v deletes Docker volumes and database data.
Do not use it on acceptance, production, or real-data deployments unless the data has been backed up and the reset is intentional.
```

Related document:

```text
HAIDAL-stack/docs/operations.md
```

## 15. Monitoring and Operations Checklist

The monitoring documentation should describe what to check for local PoC and what should be handled before acceptance or production-like deployment.

Checklist:

| Area | Expected check |
|---|---|
| VM/host | Disk, CPU, memory |
| Docker | Container health and restart status |
| EHRbase | API reachable and AQL validation passes |
| EOS | API reachable and transformation step completes |
| OMOP | Database reachable and validation counts pass |
| ATLAS/WebAPI | Routes reachable |
| Reverse proxy | Traefik routes and TLS/proxy setup where applicable |
| Backups | Backup exists and restore procedure is known |
| Logs | ETL/EOS errors can be reviewed |
| Ownership | Monitoring ownership documented before handover |

Related document:

```text
HAIDAL-stack/docs/monitoring.md
HAIDAL-stack/docs/operations.md
```

## 16. Security and Exposure Checklist

Checklist:

| Check | Expected result | Status |
|---|---|---|
| Real `.env` files not committed | Untracked and ignored | To verify |
| Demo credentials documented as demo-only | Present in configuration docs | To verify |
| Internal services local-only | Bound to `127.0.0.1` | To verify |
| Database ports not publicly exposed | Local-only or internal network only | To verify |
| Traefik dashboard not externally exposed | Local-only or disabled/secured | To verify |
| Production guidance exists | Change credentials and restrict exposure | To verify |

Run a basic credential-noise scan:

```bash
grep -RInE 'mySuperAwesomePassword123|myPassword432|ChangeMe!|admin:admin' \
  HAIDAL-stack IBD_ETL \
  --exclude-dir=.git \
  --exclude-dir=target \
  --exclude='*.env' \
  --exclude='.env.example'
```

Expected result:

```text
No active HAIDAL runtime secrets found.
```

Note:

```text
.env.example may intentionally contain runnable local PoC demo defaults.
These are acceptable only when clearly documented as demo-only.
```

## 17. Known Limitations Checklist

Known limitations should be documented and visible to evaluators.

| Limitation | Current handling | Related document |
|---|---|---|
| Demographic mapping partly completed by `omop-postfix` | Documented PoC workaround | `mapping-limitations.md` |
| Vantage6 not fully validated in current phase | Parked/future phase | `services-and-ports.md`, this checklist |
| Demo credentials are not production credentials | Documented as local PoC only | `configuration.md` |
| Local PoC networking differs from acceptance/production | Local-only ports documented | `services-and-ports.md` |
| EOS/CDM are not built locally | Image-based runtime documented | `eos-runtime.md` |
| OMOP validation is demo-count based | Synthetic IBD-specific checks | `etl-validation.md` |

## 18. Parked or Future Work

The following items are intentionally parked or future work.

### Vantage6

Vantage6-related work is parked for a later phase.

Parked items:

```text
Vantage6 image digest pinning
RabbitMQ image digest pinning
Vantage6 server/UI validation
Vantage6 firewall and external connectivity
Vantage6 monitoring and alerting
Vantage6 role decision: node-only vs server/UI hosting
```

### Mapping Improvements

Future mapping improvements:

```text
Move demographic handling fully into formal ETL/EOS mapping configuration
Improve mapping register traceability
Add more detailed source-to-openEHR-to-OMOP mapping documentation
Reduce reliance on post-processing for standard OMOP fields
Add more automated mapping validation checks
```

### Production/Acceptance Hardening

Future production-like hardening:

```text
Replace demo credentials
Define TLS/reverse-proxy setup
Define backup retention and restore testing
Define monitoring ownership
Define alert routes
Define infrastructure owner responsibilities
Restrict all non-public ports
Confirm real-data governance and access control
```

## 19. Final Handover Validation Commands

Run these commands before final handover.

From repository root:

```bash
git status
```

From `HAIDAL-stack/setup`:

```bash
cd HAIDAL-stack/setup
docker compose --env-file .env config > /tmp/haidal-compose-final.yml
docker compose --env-file .env ps
```

From `HAIDAL-stack`:

```bash
cd HAIDAL-stack
../IBD_ETL/run_aql_checks.sh
./scripts/run_ibd_omop_checks.sh
```

Optional endpoint checks:

```bash
curl -I http://127.0.0.1:8080/ehrbase/
curl -I http://127.0.0.1:8081
curl -I http://127.0.0.1:8085/atlas
curl -I http://127.0.0.1:8085/WebAPI
```

Expected handover result:

```text
Repository clean
Compose config valid
Core containers running or completed successfully
EHRbase validation passes
OMOP validation passes
Known warnings reviewed
Known limitations documented
Vantage6 parked items documented
```

## 20. Final Sign-Off Checklist

| Area | Check | Status |
|---|---|---|
| Repository | Working tree clean | To verify |
| Configuration | `.env.example` complete and demo-only | To verify |
| Input data | Synthetic IBD Excel present | To verify |
| Runtime | Uses pinned Docker images | To verify |
| Local builds | No local EOS/CDM build required | To verify |
| Services | Service/port catalogue documented | To verify |
| Security | Internal ports local-only | To verify |
| EHRbase | AQL validation passes | To verify |
| OMOP | CDM validation passes | To verify |
| Mapping | Known limitations documented | To verify |
| Persistence | OMOP named volume present | To verify |
| Operations | Backup/reset docs available | To verify |
| Monitoring | Monitoring docs available | To verify |
| Future work | Vantage6 parked items documented | To verify |

## 21. Handover Statement

Suggested wording for handover:

```text
The HAIDAL synthetic IBD PoC has been prepared for engineering handover. The repository contains a reproducible Docker Compose setup, runnable local environment examples, required synthetic input data documentation, service and port documentation, validation scripts for EHRbase and OMOP, persistent volume documentation, backup/reset guidance, monitoring notes, mapping limitation notes, and a clarified image-based runtime model. Vantage6-related work is intentionally parked for a later phase and is documented as future work.
```