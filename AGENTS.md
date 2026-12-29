## Containers

Bump the version of any container whose code, dependencies, or parent you change, in the same change. An unchanged version skips the publish, so the new image never ships. A change to a parent also bumps every child that pins it. See [Versions](docs/design/versions.md) for the bump and [Project](docs/zpecs/project.md#version-bumps) for the levels.

Point workflow and agent configs at a container version that is already published. A version the current change is still preparing does not exist when the workflow starts. Move the pin after the new version publishes.

## Releases

Each image declares its own version in the `justfile`. Compute each changed image's version from its value on `main`, not from the version already on `dev`. Increment `main`'s major, minor, or patch number once to match the whole change from `main` to `dev`, including this pull request plus any changes already on `dev` that have not shipped. Set the highest level that combined change needs. If `dev` already holds that version, keep it and do not bump it again. A smaller pull request does not lower it while larger changes are still unreleased. Bump only the images the change affects, and bump every child that pins a changed parent. Commit each changed version before posting each pull request:

* major — breaking change to an image's runtime, tools, or behavior
* minor — new backward-compatible tool or behavior
* patch — fixes and other backward-compatible updates

`dev` is the integration branch and `main` is the production branch. See [Versions](docs/design/versions.md) and [Delivery](docs/design/delivery.md).

## Zpecs

* [Milestones](docs/milestones.md) - High level objectives
* [Regressions](regressions.md) - How to organize and resolve bugs and problems found during other work
* [Code](docs/zpecs/code.md) - Read before writing code
  * [Dependencies](docs/zpecs/dependencies.md) - Read before adding, changing, or updating code dependencies
  * [Containers](docs/zpecs/containers.md) - Read before building or delivering a container image
* [Prose](docs/zpecs/prose.md) - Read before writing any kind of prose
* [Prompts](docs/zpecs/prompts.md) - Read before writing an agent prompt
* [Spec](docs/zpecs/specs.md) - Read before writing a spec
* [Project](docs/zpecs/project.md) - Read before writing a project
* [Glossary](docs/zpecs/glossary.md) - Read when a term is unclear
* [Process](docs/zpecs/process.md) - Read before planning milestones, projects, or regressions
* [Design](docs/zpecs/design.md) - Read before writing a high level design doc
