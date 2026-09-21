# HAIDAL Two-VM Deployment Architecture

## Purpose

This document defines the target HAIDAL acceptance deployment across two virtual machines.

The existing single-host Docker Compose setup remains the local Proof-of-Concept baseline. The two-VM deployment separates openEHR ingestion and transformation from OMOP analytics, while allowing only the required cross-VM database connection.

---

## Deployment Boundary

> **Public deployment placeholders:** `VM1_HOST`, `VM1_PRIVATE_IP`, `VM2_HOST`, `VM2_PRIVATE_IP`, and `HAIDAL_DNS_HOST` represent deployment-specific values. Obtain the real values from the protected deployment configuration.

| Role | Host | Components |
|---|---|---|
| VM1 — openEHR / ETL | `VM1_HOST` (`VM1_PRIVATE_IP`) | IBD ETL, EHRbase PostgreSQL, EHRbase, EOS, template upload, controlled ETL and demographic postfix jobs |
| VM2 — OMOP / analytics | `VM2_HOST` (`VM2_PRIVATE_IP`) | OMOP CDM PostgreSQL, WebAPI, ATLAS, Traefik, HTTPS nginx, and optional Achilles characterization |

---

## Data Flow

```text
Synthetic or approved IBD input
        ↓
IBD ETL on VM1
        ↓
EHRbase on VM1
        ↓
EOS on VM1
        ↓  TCP 5436 only
OMOP CDM on VM2
        ↓
WebAPI / ATLAS on VM2
```

The Vantage6 node, when configured, accesses only the local OMOP database on VM2. It must not require access to VM1 or EHRbase.

---

## Network and Exposure Matrix

| Source | Destination | Port | Purpose | Exposure |
|---|---|---|---|---|
| VM1 / `VM1_HOST` (`VM1_PRIVATE_IP`) | VM2 / `VM2_HOST` (`VM2_PRIVATE_IP`) | TCP 5436 | EOS and the temporary demographic postfix job connect to OMOP PostgreSQL | Restricted inter-VM access only |
| UM VPN technical users | VM1 / `VM1_HOST` | TCP 8080 | EHRbase REST API for administration, Postman, and validation | VPN-only; requires an approved firewall rule |
| UM VPN users | VM2 / `VM2_HOST` through `HAIDAL_DNS_HOST` | TCP 443 | ATLAS and WebAPI through the HTTPS reverse proxy | VPN-only; requires an approved firewall rule |
| Management network / bastion | Both VMs | TCP 22 | SSH administration | Restricted management access |

No VPN or public access is required for:

- EOS
- EHRbase PostgreSQL
- OMOP PostgreSQL
- RabbitMQ
- Traefik dashboard
- Vantage6 administration services
- Docker remote API

---

## Docker Networking Rules

Docker networks are local to each VM and must not be treated as shared across the two hosts.

- VM1 services may use local Docker service names such as `ehrbase` and `ehrdb`.
- VM2 services may use local Docker service names such as `haidal-cdm`, `ohdsi-webapi`, and `ohdsi-atlas`.
- EOS and the VM1 demographic postfix job must connect to OMOP using the configurable VM2 hostname and port `5436`.
- No Docker Compose `depends_on` relationship may span VM1 and VM2.
- EOS port `8081` remains internal to VM1 and must not be exposed between VMs.
- OMOP PostgreSQL must listen only on VM2's private interface at port `5436`; it must not be publicly exposed.
- EHRbase is exposed on VM1 port `8080` only through the approved VPN firewall rule.

---

## Persistent Data

| VM | Docker Volume | Purpose |
|---|---|---|
| VM1 | `ehrdb-pgdata` | EHRbase PostgreSQL data |
| VM2 | `omop-pgdata` | OMOP CDM PostgreSQL data |
| VM2 | Vantage6-specific volume, when applicable | Vantage6 node state |

Before the split deployment is started, the authoritative location of each persistent dataset must be confirmed.

The previous all-in-one stack must not remain active on both hosts.

---

## Restart Behaviour

DevOps regularly updates and reboots both VMs. Therefore:

- Long-running services use:

```yaml
restart: unless-stopped
```

- One-off jobs, including ETL, EOS triggering, demographic postfix, and Achilles, use:

```yaml
restart: "no"
```

- Health checks and explicit validation commands are used after a reboot.
- Docker Compose startup ordering is not treated as a substitute for cross-VM readiness checks.

---

## Responsibilities

| Area | Owner |
|---|---|
| VM provisioning, Docker installation, OS patching, host reboots, bastion access, and firewall rules | DevOps |
| Docker Compose configuration, container images, application configuration, templates, ETL/EOS execution, and validation evidence | HAIDAL deployment team |
| Backup scope and recovery process for persistent Docker volumes | DevOps and HAIDAL, jointly documented |

---

## Deployment Order

The two hosts must be deployed in dependency order because EOS and the VM1 demographic postfix job write to the OMOP database on VM2.

1. Create and review the real VM2 environment file and install the approved TLS certificate and private key.
2. Start VM2 using `HAIDAL-stack/scripts/up-vm2.sh`.
3. Confirm that the VM2 OMOP database is healthy and that TCP port `5436` is reachable from VM1.
4. Create and review the real VM1 environment file.
5. Start the VM1 core services using `HAIDAL-stack/scripts/up-vm1.sh`.
6. Run the controlled ETL, EOS trigger, and OMOP postfix workflow using `HAIDAL-stack/scripts/run-vm1-pipeline.sh`.
7. Validate EHRbase, OMOP, WebAPI, and ATLAS.
8. Run Achilles only when characterization is required, using `HAIDAL-stack/scripts/run-vm2-achilles.sh`.

VM2 should remain running while the VM1 pipeline executes. The Vantage6 node remains deferred until approved central-server connection details and credentials are available.

---

## Current All-in-One Compose Migration Matrix

This audit records how every service, network, and persistent volume in the current single-host `setup/compose.yaml` will be handled by the two-VM deployment.

This audit was the design baseline for the implemented VM-specific Compose files and workflow scripts. It remains as the decision record for how the original all-in-one services were separated.

### Services Moving to VM1 — openEHR / ETL

| Current service | Two-VM decision | Required change |
|---|---|---|
| `ehrdb` | Keep on VM1 | Retain `ehrdb-pgdata` and keep the database internal to VM1. Remove the local debugging port mapping unless specifically required through an approved management route. |
| `ehrbase` | Keep on VM1 | Connect only to local `ehrdb`. Bind port `8080` to VM1's approved private interface for VPN-only EHRbase access. |
| `eos-tool` | Keep on VM1 | Continue to read EHRbase locally, but replace the local `haidal-cdm` Docker hostname with configurable VM2 PostgreSQL host and port `5436`. Remove the VM2 Docker network attachment and do not expose port `8081`. |
| `ibd-etl` | Keep on VM1 as a controlled job | Upload templates and load approved IBD input into local EHRbase. It must remain a one-off job and not restart automatically after VM reboot. |
| `api-seeder` | Keep on VM1 as a controlled job | Trigger the local EOS API after ETL completion. Replace cross-host Compose dependencies with explicit workflow checks and scripts. |
| `omop-postfix` | Keep on VM1 as a controlled job | Retain the temporary demographic/date-of-birth workaround, but configure it to connect to OMOP on VM2 through TCP `5436`. |

### Services Moving to VM2 — OMOP / Analytics

| Current service | Two-VM decision | Required change |
|---|---|---|
| `haidal-cdm` | Keep on VM2 | Retain `omop-pgdata`. Publish PostgreSQL only on VM2's private interface at port `5436`, mapped to container port `5432`. Allow access only from VM1. |
| `ohdsi-webapi` | Keep on VM2 | Continue to connect to local OMOP through the VM2 Docker network. Configure its public origin for the final HTTPS ATLAS endpoint. |
| `ohdsi-atlas` | Keep on VM2 | Serve only through the VM2 HTTPS reverse proxy. Do not expose a direct ATLAS container port. |
| `traefik` | Keep on VM2 | Use as the internal application router for ATLAS and WebAPI. Disable or keep the dashboard bound to loopback only. |
| `haidal-nginx` | Implemented on VM2 | Terminates HTTPS on port `443` and forwards ATLAS and WebAPI requests to the internal Traefik router. Its certificate, key, hostname, and bind address remain deployment-specific configuration. |
| `achilles-runner` | Keep on VM2 as an optional controlled job | Run against the local OMOP database after data loading when Achilles characterisation is required. |
| `atlas-restarter` | Replaced | The VM2 deployment does not mount the Docker socket into a helper container. `run-vm2-achilles.sh --restart-analytics` performs the optional host-side analytics restart when explicitly requested. |

### Services Not Migrated as-is

| Current service or volume | Decision | Reason |
|---|---|---|
| `broadsea-content` | Defer | It is optional and not required for the initial ATLAS/WebAPI deployment. |
| `broadsea-hades` | Defer | RStudio/HADES is optional and has no approved VPN endpoint in the two-VM design. |
| `rstudio-home-data` and `rstudio-tmp-data` | Do not migrate initially | Required only if RStudio/HADES is later approved. |
| `v6-rabbitmq` | Do not migrate as-is | The target is a Vantage6 node, not the current locally hosted Vantage6 server stack. |
| `v6-postgres` and `v6-postgres-data` | Do not migrate as-is | Required by the current local Vantage6 server configuration, not automatically by the target node design. |
| `vantage6-server`, `vantage6-ui`, and `v6-init` | Replace with node-specific configuration | The final node must connect to the approved Vantage6 central server and access only local OMOP data. |
| `v6-net` | Review during Vantage6 node configuration | Create only if required by the chosen Vantage6 node deployment. |
| `atlasdb-postgres-data` | Not migrated | It is not required by the implemented VM2 Compose deployment, which retains only the `omop-pgdata` database volume. |

### Docker Network Migration

| Current network | Two-VM destination | Rule |
|---|---|---|
| `ehrbase-net` | VM1 only | Used by `ehrdb`, `ehrbase`, and VM1-side ETL/EOS components. |
| `eos-net` | VM1 only | Used for internal communication between EOS and its controlled trigger job. |
| `omop-net` | VM2 only | Used by OMOP CDM, WebAPI, ATLAS, Traefik, and VM2-side jobs. |
| `v6-net` | Deferred | Reassess when implementing the Vantage6 node. |

No Docker network spans both VMs. The only intended application connection across hosts is VM1 to VM2 PostgreSQL on TCP `5436`.

### Persistent Data Migration

| Current volume | Target location | Decision |
|---|---|---|
| `ehrdb-pgdata` | VM1 | Retain as the persistent EHRbase PostgreSQL volume. |
| `omop-pgdata` | VM2 | Retain as the persistent OMOP CDM PostgreSQL volume. |
| `v6-postgres-data` | Deferred | Do not migrate unless the selected Vantage6 node design requires it. |
| `rstudio-home-data` | Deferred | Do not migrate with the initial two-VM deployment. |
| `rstudio-tmp-data` | Deferred | Do not migrate with the initial two-VM deployment. |
| `atlasdb-postgres-data` | Not migrated | The implemented VM2 deployment does not use this volume. |

### Required Changes Identified by the Audit

- The current `eos-tool` service relies on a shared local Docker network and the hostname `haidal-cdm`; this must become a configurable VM2 PostgreSQL endpoint.
- The current OMOP PostgreSQL mapping binds to `127.0.0.1:5436:5432`; VM2 must instead bind port `5436` only on its approved private interface so VM1 can reach it.
- The current EHRbase mapping binds to `127.0.0.1:8080:8080`; VM1 must bind port `8080` on its approved private interface for VPN-only access.
- EOS port `8081` must become internal-only.
- Cross-VM sequencing cannot rely on Docker Compose `depends_on`; the ETL/EOS workflow requires explicit readiness checks.
- Long-running services must use restart policies suitable for DevOps-managed VM reboots, while one-off workflow jobs remain non-restarting.
- Current Vantage6 server, UI, RabbitMQ, and database services are not the intended target node deployment and must not be copied unchanged.


## Repository and Configuration Layout

The existing `setup/compose.yaml` remains the validated local single-host Proof-of-Concept baseline. It is not renamed, moved, or used for the two-VM acceptance deployment.

The two-VM deployment will use separate Compose files located in the existing `setup` directory. Keeping them in this directory preserves the current relative paths to the shared configuration, SQL, vocabulary, nginx, ATLAS, and EOS assets.

### Implemented Repository Layout

```text
HAIDAL-stack/
├── README.md
├── scripts/
│   ├── up-vm1.sh                # Starts and validates VM1 core services
│   ├── up-vm2.sh                # Starts and validates VM2 analytics services
│   ├── run-vm1-pipeline.sh      # Runs ETL, EOS triggering, and OMOP postfix
│   ├── run-vm2-achilles.sh      # Runs optional Achilles characterization
│   └── run_ibd_omop_checks.sh   # Existing OMOP validation helper
├── setup/
│   ├── compose.yaml             # Existing local all-in-one PoC
│   ├── compose.vm1.yaml         # VM1 openEHR and ETL deployment
│   ├── compose.vm2.yaml         # VM2 OMOP and analytics deployment
│   ├── .env.example             # Existing local PoC example
│   ├── env/
│   │   ├── vm1.env.example      # Committed VM1 configuration template
│   │   ├── vm2.env.example      # Committed VM2 configuration template
│   │   ├── vm1.env              # Real VM1 values; ignored by Git
│   │   └── vm2.env              # Real VM2 values; ignored by Git
│   ├── init/                    # OMOP and WebAPI initialization SQL
│   ├── nginx/
│   │   └── conf.d/
│   │       └── haidal.conf      # VM2 HTTPS reverse-proxy configuration
│   ├── atlas/                   # ATLAS configuration
│   ├── omop/                    # OMOP and WebAPI assets
│   ├── setup/eos/               # EOS assets used by VM1
│   ├── vocab/                   # OMOP vocabulary assets
│   ├── postmanCollection/       # Validation resource
│   ├── achilles-output/         # Generated Achilles output
│   └── v6/
│       └── server.yaml          # Legacy local Vantage6 server configuration
└── docs/
    ├── configuration.md
    ├── operations.md
    └── two-vm-architecture.md
```

The Vantage6 node configuration is not part of the initial implemented split. It will be added separately after the approved central-server details are available.

### Deployment File Responsibilities

| File | Target host | Responsibility |
|---|---|---|
| `setup/compose.yaml` | Local development only | Existing all-in-one Proof-of-Concept stack |
| `setup/compose.vm1.yaml` | VM1 — `VM1_HOST` | EHRbase PostgreSQL, EHRbase, EOS, and explicitly selected pipeline jobs |
| `setup/compose.vm2.yaml` | VM2 — `VM2_HOST` | OMOP PostgreSQL, WebAPI, ATLAS, internal Traefik, HTTPS nginx, and optional Achilles |
| `setup/env/vm1.env.example` | Version-controlled template | Documents the VM1 variables without real credentials |
| `setup/env/vm2.env.example` | Version-controlled template | Documents the VM2 variables without real credentials |
| `setup/env/vm1.env` | VM1 only | Real VM1 addresses and credentials; ignored by Git |
| `setup/env/vm2.env` | VM2 only | Real VM2 addresses, TLS paths, and credentials; ignored by Git |
| `scripts/up-vm1.sh` | VM1 | Validates configuration, starts EHRbase, checks VM2 connectivity, and then starts EOS |
| `scripts/up-vm2.sh` | VM2 | Validates configuration and TLS files, starts VM2, and checks WebAPI and ATLAS readiness |
| `scripts/run-vm1-pipeline.sh` | VM1 | Explicitly runs `ibd-etl`, `api-seeder`, and `omop-postfix` in sequence |
| `scripts/run-vm2-achilles.sh` | VM2 | Explicitly runs Achilles and optionally restarts the analytics services from the host |

### Configuration Rules

- `compose.vm1.yaml` and `compose.vm2.yaml` are independent deployments.
- Neither VM-specific Compose file may reference a Docker network belonging to the other VM.
- Neither VM-specific Compose file may contain a `depends_on` relationship for a service running on the other VM.
- Docker service names are valid only within the Docker networks on the same VM.
- VM1 services use local Docker service names for EHRbase and its PostgreSQL database.
- VM2 services use local Docker service names for OMOP PostgreSQL, WebAPI, ATLAS, Traefik, and nginx. The Vantage6 node remains deferred.
- EOS on VM1 reads from the local EHRbase service.
- EOS and the demographic postfix job on VM1 connect to OMOP through the configurable VM2 hostname and TCP port `5436`.
- VM1 must not use the old local Docker hostname `haidal-cdm` when connecting to OMOP.
- OMOP PostgreSQL on VM2 maps the approved host port `5436` to container port `5432`.
- OMOP port `5436` must bind only to the approved VM2 private interface and remain accessible only from VM1.
- EHRbase port `8080` must bind only to the approved VM1 interface used by the UM VPN firewall route.
- EOS port `8081` remains internal to VM1 and is not exposed between the VMs.
- ATLAS and WebAPI are exposed to UM VPN users only through the VM2 HTTPS reverse proxy on TCP port `443`.
- Real deployment credentials must not be committed to Git.
- Only `env/vm1.env.example` and `env/vm2.env.example` are committed.
- `env/vm1.env` and `env/vm2.env` must be excluded through `.gitignore`.
- Safe example values must clearly indicate where deployment-specific values are required.
- Long-running services must use restart policies that tolerate DevOps-managed server reboots.
- Controlled jobs such as IBD ETL, EOS triggering, demographic postfix, and Achilles must not run automatically after every VM reboot.

### Existing Asset Decisions

- The existing `compose.yaml` remains the local all-in-one PoC configuration.
- The existing `.env`, `.env_local`, `.env.example`, `up-haidal.sh`, and `up-haidal-demo.sh` remain associated with the local PoC until the two-VM deployment has been validated.
- Existing assets under `init`, `nginx`, `atlas`, `omop`, and `vocab` are reused by `compose.vm2.yaml` where applicable.
- Existing EOS assets under `setup/eos` are reused by `compose.vm1.yaml` where applicable.
- `postmanCollection` remains a validation resource and is not deployed as a container.
- `achilles-output` contains generated runtime output and is not part of the deployable configuration.
- The current `v6/server.yaml` belongs to the local Vantage6 server setup.
- The existing Vantage6 server, UI, RabbitMQ, PostgreSQL, and initialization services must not be copied unchanged into the VM2 deployment.
- A separate Vantage6 node configuration will be created under `v6/node` after the approved central Vantage6 server details are available.


### Cross-VM Environment Contract

The complete variable reference is maintained in [the configuration guide](configuration.md). The following variables form the critical contract between VM1 and VM2.

| Variable | Defined on | Required relationship |
|---|---|---|
| `EHRBASE_BIND_ADDRESS` | VM1 | Set to the approved VM1 private interface when VPN access to EHRbase is enabled. |
| `EHRBASE_HOST_PORT` | VM1 | Must remain `8080` for the approved VPN firewall route. |
| `EHRBASE_BASE_URL` | VM1 | Uses the local Docker EHRbase endpoint, normally `http://ehrbase:8080/ehrbase`. |
| `EHRBASE_API_BASE_URL` | VM1 | Optional exact openEHR REST endpoint; takes precedence over `EHRBASE_BASE_URL` for the IBD ETL. |
| `EHRBASE_SUBJECT_NAMESPACE` | VM1 | Namespace written to EHR subject external references. |
| `OMOP_DB_HOST` | VM1 | Set to the approved private hostname or IP of VM2; it must not use the local-only Docker hostname `haidal-cdm`. |
| `OMOP_DB_PORT` | VM1 | Must be `5436`, matching the port exposed by VM2 to VM1. |
| `OMOP_POSTGRES_DSN` | VM1 | Constructed from the VM2 endpoint and matching CDM database credentials. It contains a password and must not be logged. |
| `OMOP_BIND_ADDRESS` | VM2 | Set to the approved VM2 private interface, not a public or unrestricted address. |
| `OMOP_HOST_PORT` | VM2 | Must be `5436`, mapped to PostgreSQL container port `5432`. |
| `CDM_DB_NAME` | VM1 and VM2 | Must identify the same OMOP database on both VMs. |
| `CDM_DB_USER` | VM1 and VM2 | Must match the VM2 PostgreSQL user allowed to connect from VM1. |
| `CDM_DB_PASSWORD` | VM1 and VM2 | Must contain matching deployment-secret values. Real values must not be committed. |
| `CDM_SCHEMA` | VM1 and VM2 | Must remain `omop` for the current direct demographic and drug synchronization. |
| `HTTPS_BIND_ADDRESS` | VM2 | Set to the approved VM2 interface used by the VPN HTTPS route. |
| `HTTPS_HOST_PORT` | VM2 | Must remain `443` for ATLAS and WebAPI VPN access. |

The committed `env/vm1.env.example` and `env/vm2.env.example` files contain safe placeholders. Operators create ignored `env/vm1.env` and `env/vm2.env` files with the real interface addresses, hostnames, and credentials.

For the database connection to work, these settings must align:

```text
VM1 OMOP_DB_HOST
        ↓
VM2 approved private hostname or IP

VM1 OMOP_DB_PORT=5436
        ↓
VM2 OMOP_HOST_PORT=5436
        ↓
OMOP container port 5432

VM1 CDM_DB_NAME / CDM_DB_USER / CDM_DB_PASSWORD / CDM_SCHEMA
        ↓
Matching VM2 CDM database configuration
```

Docker Compose environment files provide interpolation values for the selected Compose model. The future VM-specific Compose files must explicitly pass required variables into each container through their `environment` or `env_file` configuration.

### Operational Command Convention

The repository-level workflow scripts are the normal operator interface. They select the correct Compose file and environment file and perform readiness checks.

Run the following commands from the repository root.

Start VM2 first:

```bash
./HAIDAL-stack/scripts/up-vm2.sh
```

Start the VM1 core services after VM2 is ready:

```bash
./HAIDAL-stack/scripts/up-vm1.sh
```

Run the VM1 ingestion and transformation pipeline explicitly:

```bash
./HAIDAL-stack/scripts/run-vm1-pipeline.sh
```

Run optional Achilles characterization on VM2:

```bash
./HAIDAL-stack/scripts/run-vm2-achilles.sh
```

Restart WebAPI and ATLAS after Achilles only when required:

```bash
./HAIDAL-stack/scripts/run-vm2-achilles.sh \
  --restart-analytics
```

The scripts use these ignored environment files by default:

```text
HAIDAL-stack/setup/env/vm1.env
HAIDAL-stack/setup/env/vm2.env
```

A different real environment file can be supplied without changing the repository:

```bash
VM1_ENV_FILE=/absolute/path/vm1.env \
  ./HAIDAL-stack/scripts/up-vm1.sh

VM2_ENV_FILE=/absolute/path/vm2.env \
  ./HAIDAL-stack/scripts/up-vm2.sh
```

Direct Compose commands remain useful for validation and troubleshooting. Run them from `HAIDAL-stack/setup` and always select both files explicitly:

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

Do not run bare `docker compose up` on either VM. From the `setup` directory it would select the legacy local `compose.yaml` and could start the all-in-one PoC on the wrong host.

## Related Documentation

- [Service catalogue and ports](services-and-ports.md)
- [Configuration reference](configuration.md)
- [Docker images](docker-images.md)
- [EOS runtime notes](eos-runtime.md)
- [ETL validation](etl-validation.md)
- [Handover checklist](handover-checklist.md)
- [IBD demo](ibd-demo.md)
- [Mapping limitations](mapping-limitations.md)
- [Monitoring](monitoring.md)
- [Operations, backup, restore, and reset](operations.md)
- [Troubleshooting](troubleshooting.md)
- [Release notes v0.8](release-notes-v0.8.md)
