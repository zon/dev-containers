# Milestones

## Base Image

* `base-dev` builds from a small distribution base
* `base-dev` carries git, gh, jq, python3, ralph, octoba, zpecs, and ocr, each pinned
* `base-dev` carries its own version

## Language Images

* `go-dev` builds from `base-dev` and carries the Go toolchain with gopls, staticcheck, golangci-lint, air, templ, and govulncheck
* `rust-dev` builds from `base-dev` and carries the Rust toolchain with common Rust tools
* Each language image pins its toolchain and the version of the image it builds from
* Each language image carries its own version

## Terraform Image

* `terraform-dev` builds from `go-dev` and carries Terraform
* `terraform-dev` pins the `go-dev` version it builds from
* `terraform-dev` carries its own version

## Bevy Image

* `bevy-dev` builds from `rust-dev` and carries native build dependencies for Bevy, Winit, audio, and gamepad crates
* `bevy-dev` pins the `rust-dev` version it builds from
* `bevy-dev` carries its own version

## Publishing

* The publish workflow builds, scans, and pushes each image after its parent
* An image whose version is already published is skipped
* Each image publishes with its own version tags
