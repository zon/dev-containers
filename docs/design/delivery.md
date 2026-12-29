# Delivery

## Local build

```bash
just build        # build every image
just test         # check each image carries its tools
just build-go     # build one image
```

## Publish

The `Publish containers` GitHub Actions workflow runs on pull requests, on pushes to `dev` and `main`, and on manual dispatch from either branch. The per-image check, build, scan, and push steps live in the local `.github/actions/publish-image` composite action, and the reusable `.github/workflows/publish-image.yml` workflow owns checkout, release resolution, parent resolution, GHCR login, and tagging. A publishing job therefore only declares its image, its mode, its parent dependency required on dev, and its context. Image versions come from the `justfile` through `.github/scripts/version.sh` and `scripts/release-version.sh`, so the workflow does not repeat them.

On a pull request it builds every image in one job, in parent-to-child order. The job shares one image store, so a child resolves a parent changed in the same pull request instead of a published tag. It scans each image with Trivy and pushes nothing. Pull request CI and the dev check fail when a changed image has no version bump above its version on `main`.

On `dev` it builds on one runner per image. `base-dev` runs first, `go-dev` and `rust-dev` wait for it and run in parallel, `terraform-dev` waits for `go-dev`, and `bevy-dev` waits for `rust-dev`. An image publishes only when its version is greater than `main`'s and its commit has no dev tag yet. It publishes `<version>-d<d>` and `dev`, then creates the Git tag `<image>-v<version>-d<d>`. A child builds from the parent's dev image when that parent has a dev tag at the current commit.

On `main` it builds and publishes in the same parent-to-child order. It checks changed image versions against the previous `main` commit, publishes `<version>` and `latest`, and creates the Git tag `<image>-v<version>`. A child job starts only after its parent has pushed, so its pinned parent resolves against GHCR. Each publishing job first inspects its own version tag and skips unchanged images whose version is already published.

Each publishing job is scanned as soon as it builds, so a later failure leaves earlier images published. The workflow authenticates with `GITHUB_TOKEN` using the repository's `packages: write` and `contents: write` permissions, and a concurrency group serializes runs that share a ref.

Promote `dev` to `main` with `just release`. See [Versions](versions.md#promotion).

Published packages are public so CI/CD runs and remote workflows can pull them without an image pull secret. If GitHub creates a future package as private, set it to public from **Package settings → Danger Zone → Change visibility**. Public package visibility is separate from repository visibility, and cannot be reversed.
