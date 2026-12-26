#!/usr/bin/env bash
# Keep the scheduled workflows of a public repository from being disabled after 60 days without
# activity, and fail when one of them is off.
#
# Usage: keep-schedule-enabled.sh <workflow file name>...
#   Needs GH_REPO and GH_TOKEN (actions: write).
#
# Enabling an active workflow again is reported to restart the 60 days, but GitHub does not
# document it. docs/release.md therefore also asks a person to look at the schedule.
# A workflow that a person has disabled is left alone, and reported as a failure.

set -Eeuo pipefail

die() {
  printf 'keep-schedule-enabled: error: %s\n' "$*" >&2
  exit 1
}

main() {
  [[ $# -ge 1 ]] || die "usage: keep-schedule-enabled.sh <workflow file name>..."
  local file state rc=0
  for file in "$@"; do
    state="$(gh api "repos/${GH_REPO}/actions/workflows/${file}" --jq '.state')" || die "could not read ${file}"
    case "$state" in
      active | disabled_inactivity)
        gh api --method PUT "repos/${GH_REPO}/actions/workflows/${file}/enable" >/dev/null \
          || die "could not enable ${file}"
        printf '%s: enabled (was %s)\n' "$file" "$state"
        ;;
      *)
        printf '::error::%s is not enabled: %s\n' "$file" "$state"
        rc=1
        ;;
    esac
  done
  return "$rc"
}

main "$@"
