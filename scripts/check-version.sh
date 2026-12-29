#!/usr/bin/env bash
set -euo pipefail

require_bump=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --require-bump)
            require_bump=true
            shift
            ;;
        -h|--help)
            echo "usage: $0 [--require-bump] <base-ref> [head-ref]" >&2
            exit 0
            ;;
        -*)
            echo "error: unknown option: $1" >&2
            exit 1
            ;;
        *)
            break
            ;;
    esac
done
if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "usage: $0 [--require-bump] <base-ref> [head-ref]" >&2
    exit 1
fi

base_ref="$1"
head_ref="${2:-HEAD}"

die() {
    echo "error: $*" >&2
    exit 1
}

if ! git rev-parse -q --verify "$base_ref^{commit}" > /dev/null; then
    die "Cannot find base commit '$base_ref' to check version bumps"
fi
if ! git rev-parse -q --verify "$head_ref^{commit}" > /dev/null; then
    die "Cannot find head commit '$head_ref' to check version bumps"
fi

images="base go terraform rust bevy"
semver='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'

version_variable() {
    case "$1" in
        base) echo base_version ;;
        go) echo go_dev_version ;;
        terraform) echo terraform_dev_version ;;
        rust) echo rust_dev_version ;;
        bevy) echo bevy_dev_version ;;
    esac
}

read_justfile() {
    git show "$1:justfile" 2>/dev/null || true
}

read_value() {
    local ref="$1" variable="$2"
    read_justfile "$ref" | sed -n "s/^${variable} := \"\([^\"]*\)\"/\1/p" | head -n 1
}

read_version() {
    local ref="$1" image="$2" variable
    variable="$(version_variable "$image")"
    read_value "$ref" "$variable"
}

image_variables() {
    case "$1" in
        base) echo "base_git_version base_gh_version base_ralph_version base_octoba_version base_zpecs_version base_ocr_version base_opencode_version base_argo_version base_kubectl_version" ;;
        go) echo "go_version go_gopls_version go_staticcheck_version go_golangci_lint_version go_air_version go_templ_version go_govulncheck_version" ;;
        terraform) echo "terraform_version helm_version" ;;
        rust) echo "rust_version" ;;
        bevy) echo "" ;;
    esac
}

version_gt() {
    [[ "$1" != "$2" ]] && [[ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" == "$1" ]]
}

declare -A versions=()
declare -A base_versions=()
for image in $images; do
    version="$(read_version "$head_ref" "$image")"
    if [[ ! "$version" =~ $semver ]]; then
        die "${image}-dev version on $head_ref must be semver, got '$version'"
    fi
    versions[$image]="$version"

    base_version="$(read_version "$base_ref" "$image")"
    base_version="${base_version:-0.0.0}"
    if [[ ! "$base_version" =~ $semver ]]; then
        die "${image}-dev version on $base_ref must be semver, got '$base_version'"
    fi
    base_versions[$image]="$base_version"
done

declare -A changed=()
mark_changed() {
    changed[$1]=1
}
has_changed() {
    [[ -n "${changed[$1]:-}" ]]
}

for image in $images; do
    if [[ -n "$(git diff --name-only "$base_ref...$head_ref" -- "containers/$image")" ]]; then
        mark_changed "$image"
    fi
    for variable in $(image_variables "$image"); do
        base_value="$(read_value "$base_ref" "$variable")"
        head_value="$(read_value "$head_ref" "$variable")"
        if [[ "$base_value" != "$head_value" ]]; then
            mark_changed "$image"
            break
        fi
    done
done

# A parent change ships a new parent image, so every child that pins it must
# publish a new child image too.
if has_changed base; then
    mark_changed go
    mark_changed rust
fi
if has_changed go; then
    mark_changed terraform
fi
if has_changed rust; then
    mark_changed bevy
fi

for image in $images; do
    if ! has_changed "$image"; then
        continue
    fi
    variable="$(version_variable "$image")"
    if ! version_gt "${versions[$image]}" "${base_versions[$image]}"; then
        die "${image}-dev changed since $base_ref; bump ${variable} above '${base_versions[$image]}'"
    fi
done

if [[ "$require_bump" == true ]]; then
    bumped=false
    for image in $images; do
        if version_gt "${versions[$image]}" "${base_versions[$image]}"; then
            bumped=true
            break
        fi
    done
    if [[ "$bumped" != true ]]; then
        die "No image version on $head_ref is greater than $base_ref; bump the changed image versions"
    fi
fi
