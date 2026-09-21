# EOS Runtime Usage in HAIDAL

The HAIDAL Docker Compose PoC runs EOS from a pinned prebuilt Docker image configured in `HAIDAL-stack/setup/compose.yaml`.

The active runtime configuration is:

```yaml
image: ghcr.io/sevkohler/eos@sha256:e92baaa035fadb942c57dc7be30de117905ec451fa317d189fc322cc2c3bbd33


## Image-Based Runtime Model

The HAIDAL Docker Compose PoC uses pinned prebuilt Docker images for runtime services.

The stack does not build EOS or HAIDAL-CDM locally during normal PoC startup. Therefore, old copied EOS source code, local OMOP DDL loading scripts, vocabulary-loading files, and local image-build Dockerfiles are not required for the current runtime.

If source-level changes to EOS or the HAIDAL-CDM image are required in the future, they should be handled in a dedicated development workflow or upstream repository, then published as versioned Docker images.