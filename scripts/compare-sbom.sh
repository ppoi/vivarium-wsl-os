#!/usr/bin/env bash
# Compare the Debian packages of two SBOMs (SPDX JSON, see scripts/package-rootfs.sh).
#
# Usage: compare-sbom.sh <old.spdx.json> <new.spdx.json>
#   Prints one tab-separated line "<package> <old version> <new version>" for each package that was
#   changed, added (old is "-"), or removed (new is "-"), sorted by name. Prints nothing when the
#   packages are the same. An SBOM that cannot be read, or that has no Debian package, is an error,
#   so that a broken SBOM is not taken for "no update".

set -Eeuo pipefail

die() {
  printf 'compare-sbom: error: %s\n' "$*" >&2
  exit 1
}

# list_packages <sbom>: JSON object of package name to version.
list_packages() {
  jq -e '[.packages[]
      | select(any(.externalRefs[]?; .referenceLocator | startswith("pkg:deb/")))
      | {key: .name, value: .versionInfo}]
    | if length == 0 then error("no Debian package") else from_entries end' "$1"
}

main() {
  [[ $# -eq 2 ]] || die "usage: compare-sbom.sh <old.spdx.json> <new.spdx.json>"
  local old new
  old="$(list_packages "$1")" || die "could not read the packages of $1"
  new="$(list_packages "$2")" || die "could not read the packages of $2"

  jq -rn --slurpfile old <(printf '%s' "$old") --slurpfile new <(printf '%s' "$new") '
    $old[0] as $o | $new[0] as $n
    | ($o + $n | keys[]) as $k
    | select($o[$k] != $n[$k])
    | [$k, ($o[$k] // "-"), ($n[$k] // "-")] | @tsv'
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
