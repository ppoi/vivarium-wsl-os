#!/usr/bin/env bash
# Tell which Docker packages a build would install now, and what they contain, without building.
#
# Usage: list-docker-candidate.sh <packages.json> [<docker-ce major>]
#   packages.json    output of scripts/list-sbom-packages.sh for the installed packages
#   docker-ce major  stay on it, as scripts/install-docker.sh does; default: the newest version
#   Prints packages.json with the Docker packages, and their Go modules, replaced by the newest
#   ones in Docker's apt repository. Packages are downloaded and unpacked, never installed or run.
#   Needs curl, dpkg-deb, jq, and syft.

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/docker-index.sh
source "${SCRIPT_DIR}/docker-index.sh"

die() {
  printf 'list-docker-candidate: error: %s\n' "$*" >&2
  exit 1
}

fetch() {
  curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
    --connect-timeout 20 --max-time 300 --retry 3 --retry-delay 5 --retry-all-errors "$@"
}

# newest_version: read versions on stdin and print the newest one. Fails when there is none.
newest_version() {
  local v best=""
  while IFS= read -r v; do
    if [[ -z "$best" ]] || dpkg --compare-versions "$v" gt "$best"; then best="$v"; fi
  done
  [[ -n "$best" ]] || return 1
  printf '%s\n' "$best"
}

# candidate_versions <index file> [<major>]: print "<package> <version>" for each Docker package.
candidate_versions() {
  local index="$1" major="${2:-}" package version ce=""
  for package in "${PACKAGES[@]}"; do
    case "$package" in
      docker-ce)
        if [[ -n "$major" ]]; then
          version="$(index_versions docker-ce < "$index" | select_docker_version "$major")" || return 1
        else
          version="$(index_versions docker-ce < "$index" | newest_version)" || return 1
        fi
        ce="$version"
        ;;
      docker-ce-cli) version="$ce" ;;
      *) version="$(index_versions "$package" < "$index" | newest_version)" || return 1 ;;
    esac
    printf '%s %s\n' "$package" "$version"
  done
}

main() {
  [[ $# -eq 1 || $# -eq 2 ]] || die "usage: list-docker-candidate.sh <packages.json> [<docker-ce major>]"
  local packages="$1" major="${2:-}" package version file sha256 root
  [[ -s "$packages" ]] || die "missing ${packages}"
  [[ -z "$major" || "$major" =~ ^[1-9][0-9]*$ ]] || die "invalid docker-ce major: ${major}"
  TMP="$(mktemp -d)"
  trap 'rm -rf -- "$TMP"' EXIT

  fetch --output "${TMP}/Packages" "$DOCKER_INDEX_URL" || die "could not read the index of Docker's apt repository"
  candidate_versions "${TMP}/Packages" "$major" > "${TMP}/versions" || die "a Docker package is missing in the index"
  : > "${TMP}/modules"
  while read -r package version; do
    printf '%s %s\n' "$package" "$version" >&2
    if jq -e --arg p "$package" --arg v "$version" 'any(.debs[]; .name == $p and .version == $v)' "$packages" >/dev/null; then
      jq -c --arg p "$package" '.modules[] | select(.package == $p)' "$packages" >> "${TMP}/modules"
      continue
    fi
    read -r file sha256 < <(index_file "$package" "$version" < "${TMP}/Packages") || die "no file for ${package} ${version}"
    [[ "$file" =~ ^dists/[A-Za-z0-9._~+/-]+\.deb$ && "$file" != *..* && "$sha256" =~ ^[0-9a-f]{64}$ ]] \
      || die "unexpected index entry for ${package} ${version}"
    fetch --output "${TMP}/package.deb" "${DOCKER_REPO_URL}/${file}" || die "could not download ${package} ${version}"
    printf '%s  %s\n' "$sha256" "${TMP}/package.deb" | sha256sum --check --status || die "SHA-256 mismatch for ${package} ${version}"
    root="$(mktemp -d -p "$TMP")"
    dpkg-deb --extract "${TMP}/package.deb" "$root"
    syft scan --quiet --override-default-catalogers go-module-binary-cataloger --output "spdx-json=${TMP}/sbom" "dir:${root}" \
      || die "could not list the modules of ${package} ${version}"
    jq -ce --arg p "$package" --arg v "$version" '
      [.packages[] | select(any(.externalRefs[]?; .referenceLocator | startswith("pkg:golang/")))
        | {name, version: ((.versionInfo // "") | sub("^(v|go)"; "")), package: $p} | select(.version | test("^[0-9]"))]
      + (if $p == "docker-ce-cli"
         then [{name: "github.com/docker/cli", package: $p, version: (($v | sub("^[0-9]+:"; "") | sub("-.*$"; "")) + "+incompatible")}]
         else [] end)
      | if any(.name == "stdlib") then .[] else error("no Go modules") end' "${TMP}/sbom" >> "${TMP}/modules" \
      || die "could not read the modules of ${package} ${version}"
  done < "${TMP}/versions"

  jq --slurpfile modules "${TMP}/modules" --rawfile versions "${TMP}/versions" '
    ([$versions | split("\n")[] | select(. != "") | split(" ") | {key: .[0], value: .[1]}] | from_entries) as $new
    | .debs |= map(if $new[.name] then .version = $new[.name] | .source_version = $new[.name] else . end)
    | .modules = ($modules | unique)' "$packages"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
