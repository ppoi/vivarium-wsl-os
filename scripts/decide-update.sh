#!/usr/bin/env bash
# Decide what the monthly check does with the packages of a new build.
#
# Usage: decide-update.sh <changes.tsv>
#   changes.tsv: output of scripts/compare-sbom.sh (latest published release -> new build).
#   Prints one word:
#     none     no package changed
#     release  packages changed, docker-ce keeps its major version
#     draft    docker-ce has another major version: a person must accept the release first
#   Only docker-ce decides about the major version, not containerd.io, Buildx, or Compose (#53).

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# For docker_major.
# shellcheck source=scripts/install-docker.sh
source "${SCRIPT_DIR}/install-docker.sh"

die() {
  printf 'decide-update: error: %s\n' "$*" >&2
  exit 1
}

# decide <changes.tsv>
decide() {
  local pkg old new rest old_major new_major docker_changed=""
  [[ -f "$1" ]] || die "missing $1"
  if [[ ! -s "$1" ]]; then
    echo none
    return 0
  fi
  while IFS=$'\t' read -r pkg old new rest; do
    [[ -n "$pkg" && -n "$old" && -n "$new" && -z "$rest" ]] || die "malformed line for package '${pkg}'"
    [[ "$pkg" == docker-ce ]] || continue
    old_major="$(docker_major "$old")"
    new_major="$(docker_major "$new")"
    [[ "$old_major" =~ ^[0-9]+$ && "$new_major" =~ ^[0-9]+$ ]] \
      || die "cannot compare the docker-ce versions '${old}' and '${new}'"
    [[ "$old_major" == "$new_major" ]] || docker_changed=1
  done < "$1"
  if [[ -n "$docker_changed" ]]; then
    echo draft
  else
    echo release
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  [[ $# -eq 1 ]] || die "usage: decide-update.sh <changes.tsv>"
  decide "$1"
fi
