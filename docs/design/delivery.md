# Delivery

## Local build

```bash
just build        # build every image
just test         # check each image carries its tools
just build-go     # build one image
```

## Publish

The `Publish containers` GitHub Actions workflow builds every image on pull requests and pushes `linux/amd64` images to GHCR on `main` and on manual dispatch. It builds parents before their children in the same job, so a pull request that changes both resolves the parent from that run instead of a published tag. It scans each image with Trivy, fails on a critical finding, and authenticates with `GITHUB_TOKEN` using the repository's `packages: write` permission.

Published packages are public so CI/CD runs and remote workflows can pull them without an image pull secret. If GitHub creates a future package as private, set it to public from **Package settings → Danger Zone → Change visibility**. Public package visibility is separate from repository visibility, and cannot be reversed.
