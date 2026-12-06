#!/usr/bin/env bash
# Validate a release tag before a release build (run from inside the repository).
#
# Usage: validate-release-tag.sh <tag>
#   The tag must be X.Y.Z (no leading "v"), must exist locally, and must point at a commit that
#   is reachable from origin/main. Exit status 0 when valid; otherwise prints the reason and
#   exits 1.

set -Eeuo pipefail

die() {
  printf 'validate-release-tag: error: %s\n' "$*" >&2
  exit 1
}

main() {
  [[ $# -eq 1 ]] || die "usage: validate-release-tag.sh <tag>"
  local tag="$1"

  [[ "$tag" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "tag must be X.Y.Z (no leading v): ${tag}"
  git rev-parse -q --verify "refs/tags/${tag}" >/dev/null || die "tag does not exist: ${tag}"
  git rev-parse -q --verify refs/remotes/origin/main >/dev/null || die "origin/main is not available (fetch it first)"

  local commit
  commit="$(git rev-list -n 1 "refs/tags/${tag}")"
  git merge-base --is-ancestor "$commit" refs/remotes/origin/main \
    || die "tag ${tag} points at a commit that is not on origin/main"

  printf 'tag %s is valid (commit %s)\n' "$tag" "$commit"
}

main "$@"
