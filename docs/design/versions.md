# Versions

Every image carries its own version. A change to one image bumps only that image. A change to a parent also bumps every child that pins it, so each child ships the new parent.

## Pins

Each image pins the versions of the tools it installs. A derived image also pins the version of the image it builds from, so a rebuild stays reproducible. A build needs no version arguments.

## Tags

Tags follow the same pattern for every image:

| Tag | Meaning |
| --- | --- |
| `1.2.3` | One exact build |
| `latest` | The most recent build from `main` |

Each image also records its source commit in the `org.opencontainers.image.revision` label.
