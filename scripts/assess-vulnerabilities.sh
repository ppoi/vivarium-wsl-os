#!/usr/bin/env bash
# Judge which vulnerabilities affect a list of packages, and which of them are urgent.
#
# Usage: assess-vulnerabilities.sh <packages.json> <data directory>
#   packages.json   output of scripts/list-sbom-packages.sh
#   data directory  written by scripts/fetch-vulnerability-data.sh
#   Prints a JSON list, one entry for each vulnerability and package:
#     id         CVE; or the USN, GHSA, or GO identifier when there is no CVE
#     usns       Ubuntu security notices with the fix
#     kind       ubuntu | docker
#     package    Ubuntu source package, or Docker package
#     installed  version of that package
#     fixed      version with the fix, or null. Always null for a Go module in a Docker package,
#                because the version of the module says nothing about the package.
#     priority   Ubuntu priority; for a Docker package, the severity on GitHub
#     cvss       the highest score of all sources, or null
#     urgent     CVSS 9.0 or higher, or an Ubuntu priority of critical or high (docs/requirements.md,
#                FR-11). Whether a fix exists is not part of it; see decide-vulnerability-response.sh.
#     sources    where it was found
#   Without the files about the Ubuntu packages, only the Docker packages are judged.

set -Eeuo pipefail

die() {
  printf 'assess-vulnerabilities: error: %s\n' "$*" >&2
  exit 1
}

# cvss3 (jq) is the base score of a CVSS 3.x vector, or null.
# shellcheck disable=SC2016 # jq variables
CVSS3='
  def cvss3:
    (split("/") | map(split(":") | {key: .[0], value: .[1]}) | from_entries) as $m
    | {N: 0.85, A: 0.62, L: 0.55, P: 0.2}[$m.AV // ""] as $av
    | {L: 0.77, H: 0.44}[$m.AC // ""] as $ac
    | (if $m.S == "C" then {N: 0.85, L: 0.68, H: 0.5} else {N: 0.85, L: 0.62, H: 0.27} end)[$m.PR // ""] as $pr
    | {N: 0.85, R: 0.62}[$m.UI // ""] as $ui
    | [{H: 0.56, L: 0.22, N: 0}[$m.C // "", $m.I // "", $m.A // ""]] as $cia
    | if ([$av, $ac, $pr, $ui] + $cia | any(. == null)) or ($m.S | IN("U", "C") | not) then null
      else (1 - (1 - $cia[0]) * (1 - $cia[1]) * (1 - $cia[2])) as $iss
      | (if $m.S == "C" then 7.52 * ($iss - 0.029) - 3.25 * pow($iss - 0.02; 15) else 6.42 * $iss end) as $impact
      | (8.22 * $av * $ac * $pr * $ui) as $exploit
      | if $impact <= 0 then 0
        else ([(if $m.S == "C" then 1.08 else 1 end) * ($impact + $exploit), 10] | min)
          # Round up to one decimal, as in the CVSS 3.1 specification.
          | (. * 100000 | round) as $n
          | (if $n % 10000 == 0 then $n / 10000 else ($n / 10000 | floor) + 1 end) / 10
        end
      end;'

# ubuntu_rows <packages.json> <data directory>: one JSON object for each package and source.
ubuntu_rows() {
  jq -c --slurpfile packages "$1" '
    ([$packages[0].debs[] | {key: .source, value: .source_version}] | from_entries) as $installed
    | .[] | . as $n | .fixes[] | select($installed[.source])
    | {package: .source, installed: $installed[.source], fixed, usns: [$n.usn], source: "USN"} as $row
    | if ($n.cves | length) > 0 then $n.cves[] | $row + {id, priority, cvss}
      else $row + {id: $n.usn, priority: $n.severity, cvss: null} end' "$2/usn.json"

  jq -c --slurpfile github "$2/github.json" "$CVSS3"'
    .[] | . as $m | .record as $r
    | select($r.id | startswith("UBUNTU-CVE-"))
    | ([$r.affected[] | select(.package.name == $m.name and .package.ecosystem == "Ubuntu:26.04:LTS")
        # A fix that needs Ubuntu Pro cannot be installed.
        | select((.ecosystem_specific.availability // "No subscription required") == "No subscription required")
        | .ranges[]?.events[]?.fixed | values][-1]) as $fixed
    | ($r.id | ltrimstr("UBUNTU-")) as $id
    | {package: $m.name, installed: $m.version, fixed: $fixed, id: $id, source: "OSV",
       usns: [($r.related // [])[] | select(startswith("USN-"))],
       priority: ([$r.severity[]? | select(.type == "Ubuntu").score][0]),
       cvss: ([($r.severity[]? | select(.type == "CVSS_V3").score | cvss3),
               ($github[0][$id][]?.cvss_severities | .cvss_v3.score, .cvss_v4.score)] | map(values) | max)}' \
    "$2/osv-ubuntu.json"

  jq -c --slurpfile packages "$1" '
    ([$packages[0].debs[] | {key: .name, value: .}] | from_entries) as $debs
    | .Results[].Vulnerabilities[]? | $debs[.PkgName] as $deb
    | {package: $deb.source, installed: $deb.source_version, id: .VulnerabilityID, usns: [], source: "Trivy",
       fixed: (if (.FixedVersion // "") == "" then null else .FixedVersion end),
       # Trivy writes an Ubuntu priority of negligible as LOW.
       priority: (if .SeveritySource == "ubuntu" then (.Severity | ascii_downcase) else null end),
       cvss: ([.CVSS[]? | .V3Score, .V40Score | values] | max)}' "$2/trivy.json"
}

# docker_rows <packages.json> <data directory>
docker_rows() {
  jq -c --slurpfile packages "$1" --slurpfile github "$2/github.json" '
    ([$packages[0].debs[] | {key: .name, value: .version}] | from_entries) as $debs
    | ($packages[0].modules | group_by([.name, .version]) | map({key: "\(.[0].name) \(.[0].version)", value: map(.package) | unique}) | from_entries) as $users
    | .[] | . as $m | .record as $r
    | ([$r.id, $r.aliases[]?] | (map(select(startswith("CVE-"))) + map(select(startswith("GHSA-"))) + [$r.id])[0]) as $id
    | $users["\($m.name) \($m.version)"][]
    | {package: ., installed: $debs[.], fixed: null, id: $id, usns: [], source: "OSV (\($m.name) \($m.version))",
       priority: ([$github[0][$id][]?.severity, ($r.database_specific.severity // empty | ascii_downcase)] | map(select(. != "unknown")) | .[0]),
       cvss: ([$github[0][$id][]?.cvss_severities | .cvss_v3, .cvss_v4 | select(.vector_string).score] | max)}' \
    "$2/osv-go.json"

  # Advisories of the Docker Engine project. The version ranges are free text, so only the fixed
  # versions are relied on: a version is fixed when it is not older than the newest fixed version,
  # or than the fixed version of its own major version.
  jq -c --slurpfile packages "$1" '
    def numbers: [match("[0-9]+\\.[0-9]+\\.[0-9]+"; "g").string];
    def parts: split(".") | map(tonumber);
    ($packages[0].debs[] | select(.name == "docker-ce").version) as $deb
    | ($deb | sub("^[0-9]+:"; "") | numbers[0] | parts) as $installed
    | .[] | select(.state == "published" and .withdrawn_at == null) | . as $a
    | .vulnerabilities[]? | select((.package.name // "") | test("docker engine|^docker-ce$"; "i"))
    | ((.patched_versions // "") | numbers) as $patched
    | ((.vulnerable_version_range // "") | numbers) as $range
    | ((.vulnerable_version_range // "") | [match("^\\s*>=?\\s*v?([0-9]+\\.[0-9]+\\.[0-9]+)\\s*(,\\s*<=?[^,]*)?$").captures[0].string][0]) as $from
    | (if ($patched | length) > 0
       then ($installed < ($patched | map(parts) | max)) and ($patched | any((parts)[0] == $installed[0] and (parts) <= $installed) | not)
       else ($range | length) == 0 or $installed <= ($range | map(parts) | max) end) as $affected
    | select($affected and ($from == null or $installed >= ($from | parts)))
    | {package: "docker-ce", installed: $deb, id: ($a.cve_id // $a.ghsa_id), usns: [], source: "Docker Engine advisory",
       fixed: ($patched | map(select(parts > $installed)) | min_by(parts)),
       priority: $a.severity,
       cvss: ([$a.cvss_severities | .cvss_v3, .cvss_v4 | values | select(.vector_string).score] | max)}' "$2/moby.json"

  # A CVE named in the notes of a newer version affects the installed one.
  jq -c --slurpfile packages "$1" --slurpfile github "$2/github.json" '
    def parts: split(".") | map(tonumber);
    ($packages[0].debs[] | select(.name == "docker-ce").version) as $deb
    | ($deb | sub("^[0-9]+:"; "") | sub("[-~].*$"; "") | parts) as $installed
    | .[] | select((.version | parts) > $installed) | .version as $fixed | .cves[] as $id
    | {package: "docker-ce", installed: $deb, id: $id, usns: [], source: "Docker Engine release notes", fixed: $fixed,
       priority: ([$github[0][$id][]?.severity | select(. != "unknown")][0]),
       cvss: ([$github[0][$id][]?.cvss_severities | .cvss_v3, .cvss_v4 | select(.vector_string).score] | max)}' \
    "$2/release-notes.json"
}

# split_fixed <rows>: print the rows, and add "resolved": true to those whose fixed version is
# already installed. Docker versions are compared without the epoch and the package revision.
split_fixed() {
  local row installed fixed
  jq -r '
    if [.id, .package, .installed, .fixed // "-", .usns[]] | all(test("^[A-Za-z0-9.+:~_-]+$")) then . else error("unexpected characters") end
    | (if .kind == "docker" then (.installed | sub("^[0-9]+:"; "") | sub("-.*$"; "")) else .installed end) as $installed
    | "\($installed) \(.fixed // "-") \(tojson)"' "$1" > "${TMP}/versions" || return 1
  while read -r installed fixed row; do
    if [[ "$fixed" != - ]] && ! dpkg --compare-versions "$installed" lt "$fixed"; then
      printf '%s\n' "${row%\}},\"resolved\":true}"
    else
      printf '%s\n' "$row"
    fi
  done < "${TMP}/versions"
}

main() {
  [[ $# -eq 2 ]] || die "usage: assess-vulnerabilities.sh <packages.json> <data directory>"
  local packages="$1" data="$2"
  [[ -s "$packages" && -d "$data" ]] || die "missing ${packages} or ${data}"
  TMP="$(mktemp -d)"
  trap 'rm -rf -- "$TMP"' EXIT
  : > "${TMP}/ubuntu"
  # Not "function || die": that would turn off set -e inside, and a failed source would be ignored.
  if [[ -e "${data}/usn.json" || -e "${data}/osv-ubuntu.json" || -e "${data}/trivy.json" ]]; then
    ubuntu_rows "$packages" "$data" > "${TMP}/ubuntu"
  fi
  docker_rows "$packages" "$data" > "${TMP}/docker"
  { jq -c '. + {kind: "ubuntu"}' "${TMP}/ubuntu"; jq -c '. + {kind: "docker"}' "${TMP}/docker"; } > "${TMP}/rows"
  split_fixed "${TMP}/rows" > "${TMP}/judged" || die "could not compare the versions"

  jq -s '
    group_by([.kind, .package, .id]) | map(
      map(select(.resolved | not)) as $open
      # One source says that the fix is installed, and no other knows a newer fix: resolved.
      | select(($open | length) > 0 and ((any(.resolved) and ($open | all(.fixed == null))) | not))
      | ($open | map(.cvss | values) | max) as $cvss
      | ($open | map(.priority | values)) as $priorities
      | (["critical", "high", "medium", "low", "negligible"] | map(select(IN($priorities[])))[0] // $priorities[0]) as $priority
      | {id: .[0].id, usns: ($open | map(.usns[]) | unique), kind: .[0].kind, package: .[0].package,
         installed: $open[0].installed, fixed: ($open | map(.fixed | values)[0]), priority: $priority, cvss: $cvss,
         urgent: (($cvss != null and $cvss >= 9) or $priority == "critical" or (.[0].kind == "ubuntu" and $priority == "high")),
         sources: ($open | map(.source) | unique)})
    | sort_by(.id, .package)' "${TMP}/judged"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
