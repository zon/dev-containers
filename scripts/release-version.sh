#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "usage: $0 <dev|prod> <image> [head-ref]" >&2
    exit 1
fi

mode="$1"
image="$2"
head_ref="${3:-HEAD}"

die() {
    echo "error: $*" >&2
    exit 1
}

case "$image" in
    base-dev) variable=base_version ;;
    go-dev) variable=go_dev_version ;;
    terraform-dev) variable=terraform_dev_version ;;
    rust-dev) variable=rust_dev_version ;;
    bevy-dev) variable=bevy_dev_version ;;
    *) die "unknown image: $image" ;;
esac

read_value() {
    local ref="$1" name="$2"
    git show "$ref:justfile" 2>/dev/null \
        | sed -n "s/^${name} := \"\([^\"]*\)\"/\1/p" \
        | head -n 1
}

semver='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
version="$(read_value "$head_ref" "$variable")"
if [[ ! "$version" =~ $semver ]]; then
    die "$variable on $head_ref must be semver, got '$version'"
fi

version_gt() {
    [[ "$1" != "$2" ]] && [[ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" == "$1" ]]
}

print_release() {
    echo "publish=$1"
    echo "version=$2"
    echo "channel=$3"
    echo "git-tag=$4"
}

case "$mode" in
    prod)
        print_release true "$version" latest "${image}-v${version}"
        ;;
    dev)
        if git rev-parse -q --verify refs/remotes/origin/main > /dev/null; then
            main_ref=origin/main
        elif git rev-parse -q --verify refs/heads/main > /dev/null; then
            main_ref=main
        else
            die "Cannot find main branch to check unreleased versions"
        fi
        main_version="$(read_value "$main_ref" "$variable")"
        if [[ ! "$main_version" =~ $semver ]]; then
            die "$variable on $main_ref must be semver, got '$main_version'"
        fi

        if ! version_gt "$version" "$main_version"; then
            print_release false "" "" ""
            exit 0
        fi

        dev_tag_re="^${image}-v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)-d[1-9][0-9]*$"
        if git tag --points-at "$head_ref" | grep -qE "$dev_tag_re"; then
            print_release false "" "" ""
            exit 0
        fi

        latest="$(git tag --list | grep -E "^${image}-v.*-d[1-9][0-9]*$" \
            | sed -E 's/.*-d([0-9]+)$/\1/' | sort -n | tail -n 1 || true)"
        next=$((${latest:-0} + 1))
        dev_version="${version}-d${next}"
        print_release true "$dev_version" dev "${image}-v${dev_version}"
        ;;
    *)
        die "unknown release mode: $mode"
        ;;
esac
