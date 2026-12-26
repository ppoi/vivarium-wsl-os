#!/usr/bin/env bats
# Tests for scripts/assess-vulnerabilities.sh with fixed data.

ASSESS_SH="${BATS_TEST_DIRNAME}/../scripts/assess-vulnerabilities.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  D="${TEST_ROOT}/data"
  mkdir "$D"
  echo '{"debs": [{"name": "libssl3t64", "version": "3.5.5-1ubuntu3", "source": "openssl", "source_version": "3.5.5-1ubuntu3"},
    {"name": "docker-ce", "version": "5:29.10.2-1~u", "source": "docker-ce", "source_version": "5:29.10.2-1~u"},
    {"name": "containerd.io", "version": "2.4.3-1~u", "source": "containerd.io", "source_version": "2.4.3-1~u"}],
    "modules": [{"name": "stdlib", "version": "1.27.5", "package": "docker-ce"}, {"name": "stdlib", "version": "1.27.5", "package": "containerd.io"}]}' > "${TEST_ROOT}/packages.json"
  for f in usn osv-ubuntu osv-go moby release-notes; do echo '[]' > "${D}/${f}.json"; done
  echo '{"Results": []}' > "${D}/trivy.json"
  echo '{}' > "${D}/github.json"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

assess() {
  run bash "$ASSESS_SH" "${TEST_ROOT}/packages.json" "$D"
  [ "$status" -eq 0 ]
}

# usn <priority> <cvss> <fixed>
usn() {
  jq -n --arg p "$1" --argjson c "$2" --arg f "$3" \
    '[{usn: "USN-1-1", severity: $p, cves: [{id: "CVE-2026-0001", priority: $p, cvss: $c}], fixes: [{source: "openssl", fixed: $f}]}]' > "${D}/usn.json"
}

# osv <fixed or empty> <vector> [<availability>]
osv() {
  jq -n --arg f "$1" --arg v "$2" --arg a "${3:-No subscription required}" '[{name: "openssl", version: "3.5.5-1ubuntu3", record: {
    id: "UBUNTU-CVE-2026-0001", related: ["USN-2-1"],
    severity: [{type: "CVSS_V3", score: $v}, {type: "Ubuntu", score: "medium"}],
    affected: [{package: {name: "openssl", ecosystem: "Ubuntu:26.04:LTS"}, ecosystem_specific: {availability: $a},
      ranges: [{events: ([{introduced: "0"}] + (if $f == "" then [] else [{fixed: $f}] end))}]}]}}]' > "${D}/osv-ubuntu.json"
}

# moby <patched versions> <range> <severity>
moby() {
  jq -n --arg p "$1" --arg r "$2" --arg s "$3" '[{state: "published", withdrawn_at: null, ghsa_id: "GHSA-aaaa-bbbb-cccc", cve_id: "CVE-2026-0009", severity: $s,
    cvss_severities: {cvss_v3: {vector_string: null, score: null}, cvss_v4: null},
    vulnerabilities: [{package: {name: "Docker Engine"}, vulnerable_version_range: $r, patched_versions: $p}]}]' > "${D}/moby.json"
}

@test "urgent: CVSS 9.0 or higher, or an Ubuntu priority of critical or high" {
  while read -r priority cvss urgent; do
    usn "$priority" "$cvss" 3.5.5-1ubuntu4
    assess
    jq -e --argjson u "$urgent" 'length == 1 and .[0].urgent == $u and .[0].fixed == "3.5.5-1ubuntu4" and .[0].usns == ["USN-1-1"]' <<<"$output" \
      || { echo "wrong for ${priority} ${cvss}"; return 1; }
  done <<'CASES'
medium 9.0 true
medium 8.9 false
high 5.0 true
critical null true
low null false
CASES
}

@test "the versions are compared as Debian versions" {
  usn high null 3.5.5-1ubuntu3
  assess
  [ "$output" = "[]" ]
  usn high null 3.5.5-1ubuntu10
  assess
  jq -e 'length == 1' <<<"$output"
}

@test "the CVSS 3 score is computed from the vector" {
  while read -r vector score; do
    osv "" "CVSS:3.1/${vector}"
    assess
    jq -e --argjson s "$score" '.[0].cvss == $s' <<<"$output" || { echo "wrong for ${vector}: ${output}"; return 1; }
  done <<'CASES'
AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H 9.8
AV:N/AC:L/PR:N/UI:N/S:C/C:H/I:H/A:H 10
AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:N 9.1
AV:L/AC:H/PR:L/UI:R/S:C/C:H/I:H/A:N 7.2
AV:N/AC:L/PR:L/UI:N/S:C/C:L/I:L/A:N 6.4
AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:N 0
unknown null
CASES
}

@test "a fix that needs Ubuntu Pro is not a fix" {
  osv 3.5.5-1ubuntu3+esm1 CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H "Available with Ubuntu Pro"
  assess
  jq -e 'length == 1 and .[0].fixed == null and .[0].urgent' <<<"$output"
}

@test "sources are merged, with the highest severity and the fix of any of them" {
  usn medium 5.0 3.5.5-1ubuntu4
  osv "" CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H
  echo '{"Results": [{"Vulnerabilities": [{"VulnerabilityID": "CVE-2026-0001", "PkgName": "libssl3t64", "Severity": "HIGH", "SeveritySource": "ubuntu", "CVSS": {"nvd": {"V3Score": 7.5}}}]}]}' > "${D}/trivy.json"
  assess
  jq -e 'length == 1 and .[0] == {id: "CVE-2026-0001", usns: ["USN-1-1", "USN-2-1"], kind: "ubuntu", package: "openssl", installed: "3.5.5-1ubuntu3",
    fixed: "3.5.5-1ubuntu4", priority: "high", cvss: 9.8, urgent: true, sources: ["OSV", "Trivy", "USN"]}' <<<"$output"
}

@test "a fix that is installed resolves the finding of a source that does not know it yet" {
  usn high 9.8 3.5.5-1ubuntu3
  osv "" CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H
  assess
  [ "$output" = "[]" ]
}

@test "a Go module is reported for each Docker package, with the severity on GitHub" {
  echo '[{"name": "stdlib", "version": "1.27.5", "record": {"id": "GO-2026-1", "aliases": ["GHSA-aaaa-bbbb-cccc", "CVE-2026-0005"]}}]' > "${D}/osv-go.json"
  echo '{"CVE-2026-0005": [{"severity": "critical", "cvss_severities": {"cvss_v3": {"vector_string": null, "score": 0}, "cvss_v4": {"vector_string": "CVSS:4.0/x", "score": 9.3}}}]}' > "${D}/github.json"
  assess
  jq -e 'map([.id, .package, .installed, .fixed, .cvss, .urgent]) == [["CVE-2026-0005", "containerd.io", "2.4.3-1~u", null, 9.3, true], ["CVE-2026-0005", "docker-ce", "5:29.10.2-1~u", null, 9.3, true]]' <<<"$output"
}

@test "a high severity on GitHub is not urgent; an unknown one is kept as unknown" {
  echo '[{"name": "stdlib", "version": "1.27.5", "record": {"id": "GO-2026-1", "aliases": ["CVE-2026-0005"]}}, {"name": "stdlib", "version": "1.27.5", "record": {"id": "GO-2026-2"}}]' > "${D}/osv-go.json"
  echo '{"CVE-2026-0005": [{"severity": "high", "cvss_severities": {"cvss_v3": {"vector_string": "x", "score": 8.8}}}]}' > "${D}/github.json"
  assess
  jq -e 'map(select(.package == "docker-ce") | [.id, .priority, .cvss, .urgent]) == [["CVE-2026-0005", "high", 8.8, false], ["GO-2026-2", null, null, false]]' <<<"$output"
}

@test "Docker Engine advisories: affected by the fixed versions, whatever the range looks like" {
  while IFS='|' read -r patched range affected; do
    moby "$patched" "$range" critical
    assess
    jq -e --argjson a "$affected" '(length == 1) == $a and all(.[]; .urgent and .package == "docker-ce")' <<<"$output" \
      || { echo "wrong for '${patched}' '${range}': ${output}"; return 1; }
  done <<'CASES'
29.11.0| < 29.11.0|true
29.10.2|< 29.10.2|false
29.9.3|< 29.9.3|false
28.5.3, 30.0.1|<= 28.5.2, <= 30.0.0|true
29.10.1, 30.0.1|<= 29.10.0, <= 30.0.0|false
30.0.1|>= 30.0.0, < 30.0.1|false
|<= 29.10.2|true
None|<= 28.5.2|false
> v23.0.14, > v27.1.0|<= v27.1.0|false
CASES
}

@test "a CVE in the release notes of a newer version affects the installed one" {
  echo '[{"version": "29.11.0", "cves": ["CVE-2026-0007"]}, {"version": "29.10.2", "cves": ["CVE-2026-0008"]}]' > "${D}/release-notes.json"
  assess
  jq -e 'map([.id, .fixed]) == [["CVE-2026-0007", "29.11.0"]]' <<<"$output"
}

@test "without the Ubuntu files only the Docker packages are judged; a missing Docker file is an error" {
  rm "${D}/usn.json" "${D}/osv-ubuntu.json" "${D}/trivy.json"
  assess
  [ "$output" = "[]" ]
  for f in osv-go moby release-notes github; do
    mv "${D}/${f}.json" "${TEST_ROOT}/saved"
    run bash "$ASSESS_SH" "${TEST_ROOT}/packages.json" "$D"
    [ "$status" -ne 0 ]
    mv "${TEST_ROOT}/saved" "${D}/${f}.json"
  done
}

@test "a missing Ubuntu file next to the others, or unexpected characters, is an error" {
  rm "${D}/trivy.json"
  run bash "$ASSESS_SH" "${TEST_ROOT}/packages.json" "$D"
  [ "$status" -ne 0 ]
  echo '{"Results": []}' > "${D}/trivy.json"
  usn high 9.8 '3.5.5; echo x'
  run bash "$ASSESS_SH" "${TEST_ROOT}/packages.json" "$D"
  [ "$status" -ne 0 ]
}
