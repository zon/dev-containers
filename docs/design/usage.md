# Usage

Run a workflow inside an image instead of on the developer's machine.

## CI/CD

Run a CI job inside an image:

```yaml
jobs:
  test:
    runs-on: ubuntu-latest
    container:
      image: ghcr.io/zon/go-dev:1.0.0
```

## Coding agents

Point Ralph at an image in `.ralph/config.yaml`:

```yaml
mode: remote

workflow:
  image:
    repository: ghcr.io/zon/rust-dev
    tag: 1.0.0
```

## Pinning

Pin a version tag for reproducible runs. The `latest` tag follows the `main` branch, and the `dev` tag follows the `dev` branch.
