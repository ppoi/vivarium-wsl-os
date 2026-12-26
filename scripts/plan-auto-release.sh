#!/usr/bin/env bash
# Decide what an automated release is built from and which version it gets.
#
# Usage: plan-auto-release.sh
#   Needs GH_REPO (owner/name) and GH_TOKEN. DOCKER_MAJOR (optional) is the input for the build; it
#   is only checked here, so that a wrong value fails before the build. Prints, in GITHUB_OUTPUT
#   format:
#     source_tag     tag of the latest published release (drafts and prereleases are ignored)
#     source_commit  commit of that tag
#     version        the highest X.Y.Z tag with Z + 1
#
# Building from the latest published release keeps changes on main that no person has accepted on
# WSL out of a release that is published without acceptance (#53).
#
# The branch "released" must point at source_commit. GITHUB_TOKEN may not create a tag or release on
# a commit whose workflow files differ from those of every branch, and main moves on after a
# release. When the branch is behind, the line problem=... with the command to run is printed, and
# the script fails before anything is built.

set -Eeuo pipefail

die() {
  printf 'plan-auto-release: error: %s\n' "$*" >&2
  exit 1
}

# next_version: read tag names on stdin and print the highest X.Y.Z with Z + 1. Other tags are
# ignored. Fails when there is no X.Y.Z tag.
next_version() {
  local highest
  highest="$(awk '/^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/' | sort -V | tail -n 1)"
  [[ -n "$highest" ]] || return 1
  printf '%s.%s\n' "${highest%.*}" "$((${highest##*.} + 1))"
}

# list_tags: every tag name in the repository.
list_tags() {
  gh api --paginate "repos/${GH_REPO}/git/matching-refs/tags/" --jq '.[].ref | ltrimstr("refs/tags/")'
}

# check_released_branch <source tag> <source commit>
check_released_branch() {
  local current
  current="$(gh api "repos/${GH_REPO}/git/matching-refs/heads/released" \
    --jq '.[] | select(.ref == "refs/heads/released") | .object.sha')" || die "could not read the branch released"
  if [[ "$current" != "$2" ]]; then
    printf 'problem=%s\n' "ブランチ released が、最新の正式リリース ${1} のコミットを指していません。次を実行してください: git fetch origin --tags && git push origin \"${1}^{commit}:refs/heads/released\""
    die "the branch released points at '${current:-nothing}', not at ${1} (${2})"
  fi
}

main() {
  [[ $# -eq 0 ]] || die "usage: plan-auto-release.sh"
  [[ -n "${GH_REPO:-}" ]] || die "GH_REPO is not set"
  [[ -z "${DOCKER_MAJOR:-}" || "$DOCKER_MAJOR" =~ ^[1-9][0-9]*$ ]] \
    || die "docker_major must be empty or a docker-ce major version such as 29, not a release version or tag: ${DOCKER_MAJOR}"

  local source_tag source_commit tags version
  source_tag="$(gh api "repos/${GH_REPO}/releases/latest" --jq '.tag_name')" || die "no published release was found"
  [[ "$source_tag" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "the latest release is not X.Y.Z: ${source_tag}"
  source_commit="$(gh api "repos/${GH_REPO}/commits/refs/tags/${source_tag}" --jq '.sha')" \
    || die "could not resolve tag ${source_tag}"
  [[ "$source_commit" =~ ^[0-9a-f]{40,64}$ ]] || die "unexpected commit for ${source_tag}: ${source_commit}"
  check_released_branch "$source_tag" "$source_commit"
  tags="$(list_tags)" || die "could not list the tags"
  version="$(next_version <<<"$tags")" || die "there is no X.Y.Z tag"

  printf 'source_tag=%s\nsource_commit=%s\nversion=%s\n' "$source_tag" "$source_commit" "$version"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
