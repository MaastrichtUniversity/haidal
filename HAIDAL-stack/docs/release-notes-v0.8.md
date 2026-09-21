# HAIDAL v0.8 PoC Release Notes

## Release

```text
HAIDAL v0.8 Synthetic IBD Proof of Concept
```

## Purpose

This release prepares the HAIDAL synthetic IBD Proof of Concept for engineering review, evaluator handover, and future deployment planning.

The main goal of this release is not to introduce new functionality, but to make the existing HAIDAL PoC more reproducible, documented, validated, and easier to hand over.

## Scope

The current PoC demonstrates the following data flow:

```text
Synthetic IBD Excel dataset
  -> IBD_ETL
  -> EHRbase / openEHR compositions
  -> EOS / OMOCL mapping
  -> OMOP CDM
  -> ATLAS / WebAPI
```

The release focuses on:

```text
local Docker Compose deployment
synthetic IBD demo data
openEHR validation
OMOP validation
service and port documentation
configuration cleanup
runtime clarification
mapping limitation documentation
engineering handover documentation
```

## Runtime Model

The current HAIDAL PoC uses pinned prebuilt Docker images.

The stack does not build EOS or HAIDAL-CDM locally during normal PoC startup.

EOS is run from the pinned Docker image configured in:

```text
HAIDAL-stack/setup/compose.yaml
```

Example:

```yaml
image: ghcr.io/sevkohler/eos@sha256:e92baaa035fadb942c57dc7be30de117905ec451fa317d189fc322cc2c3bbd33
```

Unused local EOS source code, local OMOP vocabulary build files, local DDL build folders, and old local image-build assets were removed from the active HAIDAL tree to keep the repository focused on the actual PoC runtime.

## Main Improvements

### 1. Configuration and Environment Setup

Added and improved runnable environment example files:

```text
HAIDAL-stack/setup/.env.example
IBD_ETL/.env.example
```

The stack can be started locally by copying the example environment file:

```bash
cd HAIDAL-stack/setup
cp .env.example .env
./up-haidal.sh
```

The `.env.example` files intentionally contain local PoC/demo defaults so that the stack can run after copying them to `.env`.

Important:

```text
The demo credentials are for local PoC use only.
They must not be used for acceptance, production, or shared deployments.
```

### 2. Required Input Data Documentation

Documented the required synthetic IBD input file:

```text
IBD_ETL/data/ibd_merge.xlsx
```

Default host path from `HAIDAL-stack/setup`:

```text
../../IBD_ETL/data/ibd_merge.xlsx
```

Default container path:

```text
/data/input.xlsx
```

The startup script now checks for the required input file before running the stack.

### 3. README Simplification

The main `HAIDAL-stack/README.md` was simplified into a shorter quickstart-style entry point.

The README now focuses on:

```text
purpose of the stack
main components
quickstart commands
main service URLs
validation commands
links to detailed documentation
```

Detailed explanations were moved into focused documents under:

```text
HAIDAL-stack/docs/
```

### 4. Docker Image Pinning

Core runtime images were pinned using immutable Docker image digests.

This improves reproducibility and avoids unexpected breakage from floating tags such as:

```text
latest
next
master
```

Vantage6-related image pinning remains parked because Vantage6 is not part of the currently validated core PoC flow.

### 5. Service and Port Documentation

Added a service catalogue documenting:

```text
service name
container name
profile
purpose
local URL
internal port
host port
credential source
expected behavior
exposure recommendation
```

Internal services such as EHRbase, EOS, OMOP PostgreSQL, EHRbase PostgreSQL, HADES/RStudio, and Traefik dashboard were documented as local-only for the local PoC setup.

### 6. Local-Only Port Hardening

Host port bindings for internal services were restricted to `127.0.0.1`.

Examples:

```text
127.0.0.1:8080 -> EHRbase
127.0.0.1:8081 -> EOS
127.0.0.1:5436 -> OMOP PostgreSQL
127.0.0.1:5433 -> EHRbase PostgreSQL
127.0.0.1:8086 -> Traefik dashboard
```

This reduces accidental exposure of local PoC services on all host interfaces.

### 7. EHRbase / openEHR Validation

Improved the EHRbase validation script:

```text
IBD_ETL/run_aql_checks.sh
```

The script validates:

```text
EHRbase API reachability
uploaded template list
EHR count
subject mapping count
composition count
composition distribution by template
optional subject-specific checks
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

### 8. OMOP / CDM Validation

Added OMOP validation script:

```text
HAIDAL-stack/scripts/run_ibd_omop_checks.sh
```

The script validates:

```text
OMOP database reachability
schema/table availability
expected row counts
basic person and visit data quality
basic condition data quality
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

Warnings may still be reviewed separately, for example unknown or unmapped OMOP concept values.

### 9. Persistent OMOP Volume

Added a named persistent Docker volume for the OMOP PostgreSQL database:

```text
omop-pgdata
```

This avoids relying on anonymous Docker volumes and makes backup, restore, and handover easier to explain.

### 10. Backup, Restore, and Reset Documentation

Added operational documentation covering:

```text
safe stop
destructive reset
backup commands
restore commands
important Docker volumes
reset script behavior
post-restore validation
```

Important warning:

```text
docker compose down -v deletes Docker volumes and database data.
Do not use it on acceptance, production, or real-data deployments unless the data has been backed up and the reset is intentional.
```

### 11. Monitoring and Health-Check Documentation

Added monitoring guidance covering:

```text
VM/host checks
Docker container checks
EHRbase API checks
EOS checks
OMOP checks
ATLAS/WebAPI checks
reverse proxy checks
backup checks
log review
alert ownership placeholders
```

This is intended as a starting point for engineering handover, not a complete production monitoring implementation.

### 12. Mapping Limitation Documentation

Added mapping limitation documentation for the current demographic mapping behavior.

The current PoC creates OMOP `person` records for all 100 synthetic IBD subjects. However, part of the demographic completion is currently handled by the `omop-postfix` step after EOS mapping.

This is documented as a PoC workaround.

Current important OMOP demographic fields:

```text
person_id
person_source_value
gender_concept_id
year_of_birth
month_of_birth
day_of_birth
```

Known limitation:

```text
Demographic mapping should ideally move into the formal ETL/EOS mapping configuration in a future version.
```

### 13. EOS Runtime Cleanup

Removed unused local upstream EOS source and local build assets from the active HAIDAL tree.

The repository now more clearly reflects the actual current runtime:

```text
Docker Compose setup
pinned Docker images
IBD_ETL scripts
mapping configuration
documentation
validation scripts
operations and handover material
```

If source-level EOS changes are needed later, they should be handled in the upstream EOS project or in a separate EOS development workflow.

### 14. Engineering Handover Checklist

Added a final engineering handover checklist:

```text
HAIDAL-stack/docs/handover-checklist.md
```

The checklist brings together:

```text
repository checks
configuration checks
input data checks
Docker runtime checks
service and port checks
EHRbase validation
OMOP validation
backup and restore checks
monitoring checks
known limitations
parked future work
handover sign-off
```

## Documentation Added or Updated

Main documentation entry point:

```text
HAIDAL-stack/README.md
```

Detailed documentation:

| Document | Purpose |
|---|---|
| `docs/configuration.md` | Environment variables, local configuration, and demo credential guidance |
| `docs/ibd-demo.md` | Required synthetic IBD input file and demo data flow |
| `docs/docker-images.md` | Docker image pinning and pending image follow-ups |
| `docs/services-and-ports.md` | Service catalogue, ports, URLs, exposure notes |
| `docs/etl-validation.md` | EHRbase and OMOP validation checks |
| `docs/mapping-limitations.md` | Known mapping limitations and `omop-postfix` demographic workaround |
| `docs/operations.md` | Backup, restore, stop, reset, and operational guidance |
| `docs/monitoring.md` | Monitoring and health-check guidance |
| `docs/eos-runtime.md` | Image-based EOS runtime explanation |
| `docs/handover-checklist.md` | Final engineering handover checklist |
| `docs/release-notes-v0.8.md` | This release note |

## Validation Commands

Run final validation before handover.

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

Expected final result:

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

## Known Limitations

### Demographic Mapping

Part of the demographic completion is currently handled by `omop-postfix` after the main EOS mapping.

This is acceptable for the current PoC, but should be improved in a future mapping version.

Future improvement:

```text
Move demographic handling into the formal ETL/EOS mapping configuration.
```

### Vantage6

Vantage6 is present in the repository but parked for a later phase.

Parked items:

```text
Vantage6 image digest pinning
RabbitMQ image digest pinning
Vantage6 server/UI validation
Vantage6 firewall and external connectivity
Vantage6 monitoring and alerting
Vantage6 role decision: node-only vs server/UI hosting
```

### Demo Credentials

The `.env.example` files contain runnable local PoC demo values.

These are not production credentials.

Before acceptance or production-like deployment:

```text
replace demo credentials
define secret management
restrict all non-public ports
define TLS/reverse proxy setup
define backup and restore responsibilities
define monitoring ownership
```

### Local PoC Exposure

The local PoC uses host port bindings for development and validation.

For acceptance or production-like environments, exposure should be restricted according to the deployment architecture and institutional security requirements.

Recommended principle:

```text
Expose only required HTTPS endpoints externally.
Keep databases, internal APIs, ETL services, and dashboards internal, VPN-only, or local-only.
```

## Parked Future Work

The following work is intentionally parked or should be handled in future stories:

```text
Vantage6 validation and hardening
Production secret management
Acceptance/production TLS and reverse proxy setup
Formal backup retention and restore testing
Monitoring ownership and alert routing
Formal mapping register expansion
Moving demographic handling into ETL/EOS mapping
Additional OMOP data-quality checks
Clean release tagging and deployment package
```

## Release Summary

This release prepares the HAIDAL v0.8 synthetic IBD PoC for technical review and handover.

The repository now provides:

```text
clear quickstart
runnable local environment examples
documented required input data
pinned Docker runtime images
service and port catalogue
local-only port hardening
EHRbase validation script
OMOP validation script
persistent OMOP database volume
backup and reset documentation
monitoring guidance
mapping limitation documentation
EOS runtime clarification
engineering handover checklist
```

## Suggested Handover Statement

```text
The HAIDAL v0.8 synthetic IBD PoC has been prepared for engineering handover. The repository contains a reproducible Docker Compose setup, runnable local environment examples, required synthetic input data documentation, service and port documentation, validation scripts for EHRbase and OMOP, persistent volume documentation, backup/reset guidance, monitoring notes, mapping limitation notes, release notes, and a clarified image-based runtime model. Vantage6-related work is intentionally parked for a later phase and documented as future work.
```