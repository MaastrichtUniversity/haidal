# Docker Image Versions

This page documents the Docker images used by the HAIDAL stack.

The stack avoids floating tags such as `latest`, `next`, and `master` where possible. Images are pinned to tested tags or immutable digests to improve reproducibility.

| Component | Image | Pinning strategy | Notes |
|---|---|---|---|
| Traefik | `docker.io/library/traefik:v2.11.33` | Version tag | Already pinned |
| Nginx | `nginx@sha256:6e23479198b998e5e25921dff8455837c7636a67111a04a635cf1bb363d199dc` | Digest | Replaces implicit `latest` |
| ATLAS | `docker.io/ohdsi/atlas@sha256:6814e8c5b5366b50bc197b1eb2881689e5852784742b91b9636eec514f5a555e` | Digest | Replaces `latest` |
| WebAPI | `docker.io/ohdsi/webapi@sha256:09a8af62f640b533bb308e5b18d2a2f55a916ebacbff139824fe042d9c94e88d` | Digest | Replaces `latest` |
| HAIDAL CDM | `datahubmaastricht/haidal-cdm@sha256:93c73d3ca3d1958ff21b7c48441e623179578033527dbda01bf6927cc63df909` | Digest | Replaces `latest` |
| EHRbase DB | `ehrbase/ehrbase-v2-postgres:16.2` | Version tag | Already pinned |
| EHRbase | `ehrbase/ehrbase@sha256:6f95647c841c014c3924a84fc8e169b79429cc231e01706e930886ff45914b78` | Digest | Replaces `next` |
| EOS | `ghcr.io/sevkohler/eos@sha256:e92baaa035fadb942c57dc7be30de117905ec451fa317d189fc322cc2c3bbd33` | Digest | Replaces `latest` |
| Curl helper | `curlimages/curl@sha256:b3f1fb2a51d923260350d21b8654bbc607164a987e2f7c84a0ac199a67df812a` | Digest | Replaces `latest` |
| Achilles | `docker.io/ohdsi/broadsea-achilles@sha256:9bae4871c3e1465f1a721fe3215f8a5fec5f2c2928408d9330a64ab32bfd6866` | Digest | Replaces `master` |
| Python ETL helper | `python@sha256:6d85378d88a19cd4d76079817532d62232be95757cb45945a99fec8e8084b9c2` | Digest | Replaces `python:3.11-slim` |

## Update Policy

Do not update image versions silently.

When an image needs to be updated:

1. Change the image tag or digest in `compose.yaml`.
2. Run `docker compose config`.
3. Start the stack from a clean local environment.
4. Run the IBD ETL demo.
5. Run EHRbase/AQL validation checks.
6. Update this document with the new tested image reference.


## Pending Digest Pinning

Most HAIDAL stack images are pinned to tested immutable digests to improve reproducibility.

The following images are intentionally left as versioned tags for now and should be pinned to digests in a follow-up task:

| Component           | Current image                                        | Reason                                                |
| ------------------- | ---------------------------------------------------- | ----------------------------------------------------- |
| Vantage6 Server     | `harbor2.vantage6.ai/infrastructure/server:cotopaxi` | Vantage6 was not part of the current smoke test scope |
| Vantage6 UI         | `harbor2.vantage6.ai/infrastructure/ui:cotopaxi`     | Vantage6 was not part of the current smoke test scope |
| RabbitMQ            | `rabbitmq:3-management`                              | Used only by the optional Vantage6 profile            |
| Vantage6 PostgreSQL | `postgres:14`                                        | Used only by the optional Vantage6 profile            |

These images are parked because the current smoke test focused on the core HAIDAL path:

```text
IBD Excel → IBD ETL → EHRbase → EOS → OMOP → WebAPI/ATLAS
```

They should be pinned after a separate Vantage6 smoke test confirms that the federation profile starts correctly.
