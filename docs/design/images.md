# Images

The images form one family. Each image starts from a small distribution base. A parent carries the tools its children share, so a child adds only what it needs.

## Family

| Image | Parent | Contents |
| --- | --- | --- |
| `ghcr.io/zon/base-dev` | Debian slim | git, gh, jq, python3, ralph, octoba, zpecs, ocr |
| `ghcr.io/zon/go-dev` | `base-dev` | Go toolchain, build-essential, gopls, staticcheck, golangci-lint, air, templ, govulncheck |
| `ghcr.io/zon/terraform-dev` | `go-dev` | Terraform, Helm, psql |
| `ghcr.io/zon/rust-dev` | `base-dev` | Rust stable with rustfmt and clippy |
| `ghcr.io/zon/bevy-dev` | `rust-dev` | Native build dependencies for Bevy, Winit, audio, and gamepad crates |

`base-dev` carries the tools every workflow shares, including the spec and code review CLIs. Each language image adds one toolchain. `terraform-dev` builds from `go-dev` because Terraform is written in Go. `bevy-dev` adds native libraries that Bevy projects need.

## Layout

```text
containers/
  base/
    Containerfile
  go/
    Containerfile
  terraform/
    Containerfile
  rust/
    Containerfile
  bevy/
    Containerfile
```

Add each new image as its own directory and a build step to `.github/workflows/publish.yml` after its parent.
