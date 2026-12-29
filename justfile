rust_version := "1.100.1"
rust_dev_version := "1.0.16"
bevy_dev_version := "1.0.16"

go_version := "1.27.5"
go_dev_version := "1.0.21"
go_gopls_version := "v0.25.0"
go_staticcheck_version := "2026.2.2"
go_golangci_lint_version := "2.16.0"
go_air_version := "v1.68.0"
go_templ_version := "v0.3.1118"
go_govulncheck_version := "v1.11.0"

terraform_version := "1.17.3"
helm_version := "v4.3.3"
terraform_dev_version := "1.1.17"

base_version := "1.0.16"
base_git_version := "2.56.1"
base_gh_version := "2.108.0"
base_ralph_version := "29.2.16-dev"
base_octoba_version := "1.0.0-d87"
base_zpecs_version := "0.16.0"
base_ocr_version := "1.14.11"
base_opencode_version := "2.6.7"
base_argo_version := "v4.1.7"
base_kubectl_version := "v1.38.0"

base_image := "ghcr.io/zon/base-dev"
go_image := "ghcr.io/zon/go-dev"
terraform_image := "ghcr.io/zon/terraform-dev"
rust_image := "ghcr.io/zon/rust-dev"
bevy_image := "ghcr.io/zon/bevy-dev"

# List the available recipes.
default:
    @just --list

# Trigger the dependency update workflow.
update:
    octoba publish dev-containers.update

# Promote dev to main.
release:
    @./scripts/release.sh

# Build every image.
build: build-base build-go build-terraform build-rust build-bevy

# Confirm every built image carries its version and tools.
test: test-publish test-ralph-image test-versions test-versioning test-build-recipes test-test-recipes test-base test-go test-terraform test-rust test-bevy

# Confirm the aggregate build recipe builds every image and each per-image recipe builds one.
test-build-recipes:
    tests/build-recipes.sh

# Confirm the aggregate test recipe checks every image and each per-image recipe checks one.
test-test-recipes:
    tests/test-recipes.sh

# Confirm a change to one image's version leaves the others unchanged.
test-versions:
    tests/version-independence.sh

# Confirm version bumps and release versions follow the dev and main rules.
test-versioning:
    tests/versioning.sh

# Confirm the publish workflow builds every image and only pushes off pull requests.
test-publish:
    tests/publish-workflow.sh

# Confirm the old Ralph Rust image is removed and no image builds from Ralph.
test-ralph-image:
    tests/ralph-image.sh

# Push every local development tag to GHCR.
push: push-base push-go push-terraform push-rust push-bevy

# Build the base development image.
build-base:
    podman build \
      --build-arg BASE_VERSION={{base_version}} \
      -t {{base_image}}:dev \
      -t {{base_image}}:{{base_version}} \
      -f containers/base/Containerfile containers/base

# Confirm the base image carries its version, pinned tools, and Ralph runtime.
test-base: build-base
    podman image exists {{base_image}}:{{base_version}}
    test "$(podman image inspect --format '{{"{{"}} index .Config.Labels "org.opencontainers.image.version" {{"}}"}}' {{base_image}}:dev)" = "{{base_version}}"
    podman run --rm --entrypoint /bin/sh {{base_image}}:dev -lc \
      'git --version | grep -F {{base_git_version}} \
       && gh --version | grep -F {{base_gh_version}} \
       && jq --version \
       && python3 --version \
       && ralph --version | grep -F {{base_ralph_version}} \
       && octoba --version | grep -F {{base_octoba_version}} \
       && zpecs --version | grep -F {{base_zpecs_version}} \
       && ocr --version | grep -F {{base_ocr_version}} \
       && opencode --version | grep -F {{base_opencode_version}} \
       && argo version | grep -F {{base_argo_version}} \
       && kubectl version --client | grep -F {{base_kubectl_version}}'

# Push the base development tag to GHCR.
push-base:
    podman push {{base_image}}:dev

# Build the Go development image.
build-go: build-base
    podman build \
      --build-arg GO_DEV_VERSION={{go_dev_version}} \
      -t {{go_image}}:dev \
      -t {{go_image}}:{{go_dev_version}} \
      -f containers/go/Containerfile containers/go

# Confirm the Go image carries its version, pinned parent, toolchain, and tools.
test-go: build-go
    podman image exists {{go_image}}:{{go_dev_version}}
    test "$(podman image inspect --format '{{"{{"}} index .Config.Labels "org.opencontainers.image.version" {{"}}"}}' {{go_image}}:dev)" = "{{go_dev_version}}"
    grep -qF 'ARG BASE_IMAGE=ghcr.io/zon/base-dev:{{base_version}}' containers/go/Containerfile
    podman run --rm --entrypoint /bin/sh {{go_image}}:dev -c \
      'go version | grep -F {{go_version}} \
       && gcc --version | grep -F gcc \
       && gopls version | grep -F {{go_gopls_version}} \
       && staticcheck --version | grep -F {{go_staticcheck_version}} \
       && golangci-lint version | grep -F {{go_golangci_lint_version}} \
       && command -v air \
       && templ version | grep -F {{go_templ_version}} \
       && govulncheck -version'

# Push the Go development tag to GHCR.
push-go:
    podman push {{go_image}}:dev

# Build the Terraform development image.
build-terraform: build-go
    podman build \
      --build-arg TERRAFORM_DEV_VERSION={{terraform_dev_version}} \
      -t {{terraform_image}}:dev \
      -t {{terraform_image}}:{{terraform_dev_version}} \
      -f containers/terraform/Containerfile containers/terraform

# Confirm the Terraform image carries its version, pinned parent, and tools.
test-terraform: build-terraform
    podman image exists {{terraform_image}}:{{terraform_dev_version}}
    test "$(podman image inspect --format '{{"{{"}} index .Config.Labels "org.opencontainers.image.version" {{"}}"}}' {{terraform_image}}:dev)" = "{{terraform_dev_version}}"
    grep -qF 'ARG GO_IMAGE=ghcr.io/zon/go-dev:{{go_dev_version}}' containers/terraform/Containerfile
    podman run --rm --entrypoint /bin/sh {{terraform_image}}:dev -lc \
      'terraform version | grep -F {{terraform_version}} \
       && helm version | grep -F {{helm_version}} \
       && psql --version | grep -F psql'

# Push the Terraform development tag to GHCR.
push-terraform:
    podman push {{terraform_image}}:dev

# Build the Rust development image.
build-rust: build-base
    podman build \
      --build-arg RUST_DEV_VERSION={{rust_dev_version}} \
      -t {{rust_image}}:dev \
      -t {{rust_image}}:{{rust_dev_version}} \
      -f containers/rust/Containerfile containers/rust

# Confirm the Rust image carries its version, pinned parent, toolchain, and no Bevy native libraries.
test-rust: build-rust
    podman image exists {{rust_image}}:{{rust_dev_version}}
    test "$(podman image inspect --format '{{"{{"}} index .Config.Labels "org.opencontainers.image.version" {{"}}"}}' {{rust_image}}:dev)" = "{{rust_dev_version}}"
    grep -qF 'ARG BASE_IMAGE=ghcr.io/zon/base-dev:{{base_version}}' containers/rust/Containerfile
    podman run --rm --entrypoint /bin/sh {{rust_image}}:dev -lc \
      'rustc --version | grep -F {{rust_version}} \
       && cargo --version | grep -F {{rust_version}} \
       && rustfmt --version | grep -F rustfmt \
       && cargo clippy --version | grep -F clippy \
       && ! dpkg -s libasound2-dev libudev-dev libx11-dev libxcursor-dev \
            libxi-dev libxrandr-dev libxkbcommon-dev libwayland-dev 2>/dev/null \
          | grep -q "^Status: install ok installed"'

# Push the Rust development tag to GHCR.
push-rust:
    podman push {{rust_image}}:dev

# Build the Bevy development image.
build-bevy: build-rust
    podman build \
      --build-arg BEVY_DEV_VERSION={{bevy_dev_version}} \
      -t {{bevy_image}}:dev \
      -t {{bevy_image}}:{{bevy_dev_version}} \
      -f containers/bevy/Containerfile containers/bevy

# Confirm the Bevy image carries its version, pinned parent, toolchain, and native libraries.
test-bevy: build-bevy
    podman image exists {{bevy_image}}:{{bevy_dev_version}}
    test "$(podman image inspect --format '{{"{{"}} index .Config.Labels "org.opencontainers.image.version" {{"}}"}}' {{bevy_image}}:dev)" = "{{bevy_dev_version}}"
    grep -qF 'ARG RUST_IMAGE=ghcr.io/zon/rust-dev:{{rust_dev_version}}' containers/bevy/Containerfile
    podman run --rm --entrypoint /bin/sh {{bevy_image}}:dev -lc \
      'rustc --version | grep -F {{rust_version}} \
       && cargo --version | grep -F {{rust_version}} \
       && for package in libasound2-dev libudev-dev libx11-dev libxcursor-dev \
            libxi-dev libxrandr-dev libxkbcommon-dev libxkbcommon-x11-0 \
            libwayland-dev; do \
            dpkg -s "$package" >/dev/null || exit 1; \
          done \
       && pkg-config --exists alsa libudev x11 xcursor xi xrandr xkbcommon wayland-client'

# Push the Bevy development tag to GHCR.
push-bevy:
    podman push {{bevy_image}}:dev
