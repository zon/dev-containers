# Delivery

## Local build

```bash
just build        # build every image
just test         # check each image carries its tools
just build-go     # build one image
```

## Publish

The `Publish containers` GitHub Actions workflow runs on pull requests, on `main`, and on manual dispatch. The per-image check, build, scan, and push steps live in the local `.github/actions/publish-image` composite action, and the reusable `.github/workflows/publish-image.yml` workflow owns checkout, version resolution, Buildx setup, and GHCR login. A publishing job therefore only declares its image, its parent dependency, and its context. Image versions come from the `justfile` through `.github/scripts/version.sh`, so the workflow does not repeat them.

On a pull request it builds every image in one job, in parent-to-child order. The job shares one image store, so a child resolves a parent changed in the same pull request instead of a published tag. It scans each image with Trivy and pushes nothing.

On `main` and on manual dispatch it builds on one runner per image. `base-dev` runs first, `go-dev` and `rust-dev` wait for it and run in parallel, `terraform-dev` waits for `go-dev`, and `bevy-dev` waits for `rust-dev`. A child job starts only after its parent has pushed, so `FROM` resolves against GHCR. Each image is scanned and pushed as soon as it builds, so a later failure leaves earlier images published.

Each publishing job first inspects its own version tag. If the tag exists, the job skips the build, scan, and push. The version tag therefore marks an immutable published image: a change to an image must bump its version or it will not be rebuilt. The skip check only trusts the version tag on the default branch, because a manual dispatch from another branch publishes only a `sha-` tag.

The workflow authenticates with `GITHUB_TOKEN` using the repository's `packages: write` permission, and a concurrency group serializes runs that share a ref.

Published packages are public so CI/CD runs and remote workflows can pull them without an image pull secret. If GitHub creates a future package as private, set it to public from **Package settings → Danger Zone → Change visibility**. Public package visibility is separate from repository visibility, and cannot be reversed.
