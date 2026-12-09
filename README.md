# Dev Containers

Container images for CI/CD pipelines and coding agents. Each image starts from a small distribution base and installs the development tools a workflow needs, so a build, test, or agent run happens inside the image instead of on the developer's machine.

The images form one family. `base-dev` carries shared tools, language images add one toolchain, and specialized images add the native libraries a project type needs.

| Image | Parent |
| --- | --- |
| `ghcr.io/zon/base-dev` | Debian slim |
| `ghcr.io/zon/go-dev` | `base-dev` |
| `ghcr.io/zon/terraform-dev` | `go-dev` |
| `ghcr.io/zon/rust-dev` | `base-dev` |
| `ghcr.io/zon/bevy-dev` | `rust-dev` |

Run an image by its version tag, for example `ghcr.io/zon/go-dev:1.0.0`.

See [Design](docs/design/README.md) for the image contents, versioning, usage, and delivery.
