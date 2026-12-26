#!/usr/bin/env bash
# First stage of the weekly check: look for early signs in the CVE feed of Cloudflare Radar Zero
# Wire. The result is only written to the log; the second stage decides (check-vulnerabilities.sh).
#
# Usage: scan-zero-wire.sh fetch <output file>
#          Download the critical and the high feed, and write the entries that name a keyword:
#          [{id, title, severity}]. Fails when a feed cannot be read.
#        scan-zero-wire.sh report <file written by fetch> <findings.json>
#          Print each entry, and whether the second stage found it in the packages.
#   The feed has only the last 100 entries of each severity, which is less than a week.

set -Eeuo pipefail

FEED_URL="https://radar.cloudflare.com/zero-wire/cves/feed"
KEYWORDS='ubuntu|docker|moby|containerd|runc|buildkit|buildx'

die() {
  printf 'scan-zero-wire: error: %s\n' "$*" >&2
  exit 1
}

# match_feed: read a feed (JSON Feed) on stdin and print the matching entries. A feed without
# entries is an error.
match_feed() {
  jq -e --arg keywords "\\b(${KEYWORDS})\\b" '
    if (.items | length) == 0 then error("the feed is empty") else . end
    | [.items[] | {id: ._cve.id, title: (.title | gsub("[[:cntrl:]]"; " ") | .[0:200]), severity: ._cve.severity}
        + {text: "\(.title) \(.summary // "")"}
      | if (.id // "") | test("^CVE-[0-9]{4}-[0-9]{4,}$") then . else error("unexpected entry") end
      | select(.text | test($keywords; "i")) | del(.text)]'
}

main() {
  case "${1:-}" in
    fetch)
      [[ $# -eq 2 ]] || die "usage: scan-zero-wire.sh fetch <output file>"
      local severity
      TMP="$(mktemp -d)"
      trap 'rm -rf -- "$TMP"' EXIT
      for severity in critical high; do
        curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 --connect-timeout 20 --max-time 60 \
          --retry 3 --retry-delay 5 --retry-all-errors "${FEED_URL}?format=json&severity=${severity}" \
          | match_feed > "${TMP}/${severity}" || die "could not read the ${severity} feed"
      done
      jq -s 'add | unique' "${TMP}/critical" "${TMP}/high" > "$2"
      ;;
    report)
      [[ $# -eq 3 ]] || die "usage: scan-zero-wire.sh report <file written by fetch> <findings.json>"
      jq -r --slurpfile findings "$3" '
        "Zero Wire: \(length) entries name a keyword",
        (.[] | . as $e | ([$findings[0][] | select(.id == $e.id).package] | join(", ")) as $packages
          | "\(.id) (\(.severity)): " + (if $packages == "" then "effect on the packages not confirmed" else "affects \($packages)" end) + ": \(.title)")' "$2"
      ;;
    *) die "usage: scan-zero-wire.sh fetch|report ..." ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
