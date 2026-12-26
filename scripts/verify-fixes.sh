#!/usr/bin/env bash
# Check that a new build has the fixes it was made for, before it is published.
#
# Usage: verify-fixes.sh <decision.json> <sbom.spdx.json of the build> <empty work directory>
#   Judges the packages of the build in the same way as those of the latest release. Prints each
#   vulnerability in "targets" of decision.json, and fails when one of them still affects the build.
#   For a failure, a line problem=... is added to GITHUB_OUTPUT.

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

die() {
  printf 'verify-fixes: error: %s\n' "$*" >&2
  exit 1
}

# remaining <decision.json> <findings.json>: the targets that are still found, as one line.
remaining() {
  jq -r --slurpfile findings "$2" '
    [.targets[] | . as $t | select(any($findings[0][]; .id == $t.id and .package == $t.package)) | "\(.id) (\(.package))"] | join(", ")' "$1"
}

main() {
  [[ $# -eq 3 ]] || die "usage: verify-fixes.sh <decision.json> <sbom.spdx.json> <work directory>"
  local decision="$1" sbom="$2" work="$3" left
  jq -e '.targets | length > 0' "$decision" >/dev/null || die "no vulnerability to check in ${decision}"
  mkdir -p "$work"
  bash "${SCRIPT_DIR}/list-sbom-packages.sh" "$sbom" > "${work}/packages.json"
  bash "${SCRIPT_DIR}/fetch-vulnerability-data.sh" "${work}/packages.json" "${work}/data"
  bash "${SCRIPT_DIR}/assess-vulnerabilities.sh" "${work}/packages.json" "${work}/data" > "${work}/findings.json"

  left="$(remaining "$decision" "${work}/findings.json")"
  if [[ -n "$left" ]]; then
    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
      printf 'problem=%s\n' "構築した成果物に、修正が入っていませんでした。公開していません: ${left}" >> "$GITHUB_OUTPUT"
    fi
    die "the build still has: ${left}"
  fi
  jq -r '.targets[] | "fixed in the build: \(.id) (\(.package))"' "$decision"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
