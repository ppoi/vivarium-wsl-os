#!/usr/bin/env bash
# Second stage of the weekly check: judge the packages of the latest published release, and decide
# whether to release.
#
# Usage: check-vulnerabilities.sh <sbom.spdx.json> <empty work directory>
#   Needs GH_REPO, GH_TOKEN (issues: read), and the commands of the scripts it calls. Writes
#   decision.json (see scripts/decide-vulnerability-response.sh), and the files it is based on, to
#   the work directory.

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# For docker_major.
# shellcheck source=scripts/install-docker.sh
source "${SCRIPT_DIR}/install-docker.sh"

# Vulnerabilities that a person has judged to have no effect; reviewed in a pull request.
EXCEPTIONS="${SCRIPT_DIR}/../config/vulnerability-exceptions.json"

die() {
  printf 'check-vulnerabilities: error: %s\n' "$*" >&2
  exit 1
}

docker_ce_version() {
  jq -r '.debs[] | select(.name == "docker-ce").version' "$1"
}

# judge <name prefix> [docker]: from <prefix>packages.json to <prefix>findings.json.
judge() {
  local prefix="$1"
  shift
  bash "${SCRIPT_DIR}/fetch-vulnerability-data.sh" "${WORK}/${prefix}packages.json" "${WORK}/${prefix}data" "$@"
  bash "${SCRIPT_DIR}/assess-vulnerabilities.sh" "${WORK}/${prefix}packages.json" "${WORK}/${prefix}data" > "${WORK}/${prefix}findings.json"
}

main() {
  [[ $# -eq 2 ]] || die "usage: check-vulnerabilities.sh <sbom.spdx.json> <work directory>"
  [[ -n "${GH_REPO:-}" ]] || die "GH_REPO is not set"
  WORK="$2"
  local major
  mkdir -p "$WORK"
  [[ -z "$(ls -A "$WORK")" ]] || die "not empty: ${WORK}"

  bash "${SCRIPT_DIR}/list-sbom-packages.sh" "$1" > "${WORK}/packages.json"
  judge ""
  mv "${WORK}/findings.json" "${WORK}/all-findings.json"
  bash "${SCRIPT_DIR}/apply-vulnerability-exceptions.sh" "$EXCEPTIONS" "${WORK}/all-findings.json" > "${WORK}/findings.json"
  if jq -e 'any(.[]; .urgent and .kind == "docker")' "${WORK}/findings.json" >/dev/null; then
    major="$(docker_major "$(docker_ce_version "${WORK}/packages.json")")"
    echo "an urgent vulnerability affects a Docker package; judging the newest packages of docker-ce ${major}" >&2
    bash "${SCRIPT_DIR}/list-docker-candidate.sh" "${WORK}/packages.json" "$major" > "${WORK}/current-packages.json"
    judge current- docker
    bash "${SCRIPT_DIR}/list-docker-candidate.sh" "${WORK}/packages.json" > "${WORK}/newest-packages.json"
    if [[ "$(docker_major "$(docker_ce_version "${WORK}/newest-packages.json")")" != "$major" ]]; then
      mv "${WORK}/newest-packages.json" "${WORK}/latest-packages.json"
      judge latest- docker
    fi
  fi

  gh api --paginate "repos/${GH_REPO}/issues?state=all&per_page=100" | jq -s 'add // []' > "${WORK}/issues.json" \
    || die "could not read the issues"
  bash "${SCRIPT_DIR}/decide-vulnerability-response.sh" "$WORK" > "${WORK}/decision.json"

  jq -r '"\(length) vulnerabilities affect the packages; \(map(select(.urgent)) | length) are urgent",
    (map(select(.cvss == null and (.priority == null or .priority == "untriaged")))[] | "severity unknown, not judged as urgent: \(.id) (\(.package))"),
    (.[] | select(.exception) | "excluded, confirmed on \(.exception.confirmed): \(.id) (\(.package) \(.installed)): \(.exception.reason)"),
    (.[] | select(.recheck) | "excluded for another version only, needs another look: \(.id) (\(.package) \(.installed))")' "${WORK}/findings.json"
  jq -r '"decision: \(.kind)", (.targets[] | "to fix: \(.id) (\(.package) \(.installed) -> \(.fixed))"),
    (.pending[] | "to report, \(.reason): \(.id) (\(.package) \(.installed))"),
    (.known[] | "reported before, \(.reason): \(.id) (\(.package) \(.installed))")' "${WORK}/decision.json"
  jq -r --slurpfile findings "${WORK}/findings.json" '[.[].cves[]] | unique[] | select(IN($findings[0][].id) | not)
    | "named in the announcements of Docker, does not affect these packages: \(.)"' "${WORK}/data/announcements.json"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
