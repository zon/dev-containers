# Versions

Every image carries its own version. A change to one image bumps only that image. A change to a parent also bumps every child that pins it, so each child ships the new parent.

## Pins

Each image pins the versions of the tools it installs. A derived image also pins the version of the image it builds from, so a rebuild stays reproducible. A build needs no version arguments.

## Versions in the Justfile

Each image's next production version lives in the `justfile`. Set a changed image's version relative to its value on `main`, not from the version already on `dev`. Increment `main`'s major, minor, or patch number once to match the combined change from `main` to `dev`, including the pull request plus any changes already on `dev` that have not shipped. Set the highest level that combined change needs, keep the version when `dev` already holds it, and do not lower it while larger changes remain unreleased.

With no version on `main`, the base is `0.0.0`. Bump a parent and every child that pins it together. Write and commit each changed version before posting each pull request.

* major — breaking change to an image's runtime, tools, or behavior
* minor — new backward-compatible tool or behavior
* patch — fixes and other backward-compatible updates

## Branches

* `dev` — integration branch. A push publishes a dev image for each unreleased version and tags the commit.
* `main` — production branch. A push publishes a production image for each changed version and tags the commit.

## Tags

Each image publishes to GHCR. Image tags follow the same pattern for every image:

| Tag | Meaning |
| --- | --- |
| `1.2.3` | One exact production build from `main` |
| `latest` | The most recent production build from `main` |
| `1.2.3-d4` | One dev build from `dev` |
| `dev` | The most recent dev build from `dev` |
| `sha-<short>` | One build from a source commit |

Each image also records its source commit in the `org.opencontainers.image.revision` label.

A production release creates the Git tag `<image>-v1.2.3`. A dev release creates the Git tag `<image>-v1.2.3-d4`, where `-d<d>` is one more than the newest dev tag for that image. Dev tags do not set the version.

## Checks

Pull request CI and the dev release check each changed image against `main` and fail when its version is not greater. The production release checks each changed image against the previous `main` commit.

A dev build skips an image whose version is not greater than `main`'s, or whose commit already has a dev tag. A production build skips an image whose version tag is already published.

## Promotion

Promote `dev` to `main` with:

```sh
just release
```

The recipe fetches both branches, checks that every changed image is bumped, that every unreleased image has a dev release tag at the `dev` tip, and that `dev` contains `main`. It fast-forwards `main` to `dev` and pushes.
