
# HAIDAL

**Health AI & Data Alliance Limburg**

HAIDAL provides a reproducible health-data integration environment based on openEHR and the OMOP Common Data Model. It includes Docker-based infrastructure and an example IBD ETL workflow.

The included demonstration data is entirely synthetic and contains no real patient information.

## Components

-   `HAIDAL-stack/` — Docker Compose services for openEHR, EOS, OMOP, ATLAS, WebAPI, and supporting components.

-   `IBD_ETL/` — Python ETL code, openEHR templates, OMOP mappings, and synthetic IBD demonstration data.


## Requirements

-   Linux or a Linux virtual machine

-   Docker Engine

-   Docker Compose v2

-   Git


## Quick start

Clone the repository:

```bash
git clone https://github.com/MaastrichtUniversity/haidal.git
cd haidal/HAIDAL-stack/setup

```

Create your local configuration:

```bash
cp .env.example .env
nano .env

```

Replace all credential placeholders before starting the stack. Never commit the resulting `.env` file.

Start the local demonstration:

```bash
./up-haidal.sh

```

See the [HAIDAL stack guide](HAIDAL-stack/README.md) for verification, troubleshooting, and cleanup instructions.

## Two-VM deployment

For the separated openEHR and OMOP deployment, see:

-   [Two-VM architecture](HAIDAL-stack/docs/two-vm-architecture.md)

-   [Configuration reference](HAIDAL-stack/docs/configuration.md)

-   [Operations guide](HAIDAL-stack/docs/operations.md)


## Security notice

The provided settings and data are intended for local demonstration and evaluation. Review all credentials, network exposure, TLS configuration, access controls, and backup procedures before production use.

Do not commit passwords, tokens, certificates, private keys, real patient data, or institution-specific infrastructure details.

## License

HAIDAL is available under the [Apache License 2.0](LICENSE).