#!/usr/bin/env bats
# Tests for scripts/notify-owner.sh. gh is replaced by a stub that records the issue.

NOTIFY_SH="${BATS_TEST_DIRNAME}/../scripts/notify-owner.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  export ISSUE="${TEST_ROOT}/issue"
  mkdir "${TEST_ROOT}/bin"
  cat > "${TEST_ROOT}/bin/gh" <<'STUB'
#!/usr/bin/env bash
[ -z "${GH_FAIL:-}" ] || exit 1
for a in "$@"; do
  case "$a" in
    title=*) echo "TITLE ${a#title=}" >> "$ISSUE" ;;
    body=@*) cat "${a#body=@}" >> "$ISSUE" ;;
  esac
done
echo https://example.invalid/issues/1
STUB
  chmod +x "${TEST_ROOT}/bin/gh"
  export PATH="${TEST_ROOT}/bin:${PATH}"
  export GH_REPO=owner/repo OWNER=owner TRIGGER=monthly VERSION=0.2.2 SOURCE_TAG=0.2.1 DRY_RUN=false
  export RUN_URL=https://example.invalid/run/1 RELEASE_URL=https://example.invalid/release
  export CHANGES="${TEST_ROOT}/changes.tsv" KIND=release
  unset VULNERABILITIES WARNING
  printf 'libc6\t2.43-1\t2.43-2\n' > "$CHANGES"
  export NEEDS='{"plan":{"result":"success"},"build":{"result":"success"},"compare":{"result":"success"},"publish":{"result":"success"}}'
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "a release mentions the owner, with the versions and the links" {
  run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  grep -q '^TITLE .*0.2.2 を公開しました' "$ISSUE"
  grep -qx '@owner' "$ISSUE"
  grep -q '契機: 月次のパッケージ更新チェック' "$ISSUE"
  grep -qF '| `libc6` | 2.43-1 | 2.43-2 |' "$ISSUE"
  grep -q 'https://example.invalid/release' "$ISSUE"
  grep -q 'https://example.invalid/run/1' "$ISSUE"
  grep -q '必要な対応' "$ISSUE"
}

@test "a draft asks for acceptance" {
  KIND=draft run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  grep -q '^TITLE .*0.2.2 の受入をお願いします' "$ISSUE"
  grep -q '受入チェックリスト' "$ISSUE"
}

@test "nothing to release: no issue" {
  NEEDS='{"plan":{"result":"success"},"publish":{"result":"skipped"}}' KIND=none RELEASE_URL='' run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  [ ! -e "$ISSUE" ]
}

@test "a failed or cancelled job is reported, even without any other information" {
  for result in failure cancelled; do
    rm -f "$ISSUE"
    NEEDS="{\"plan\":{\"result\":\"success\"},\"build\":{\"result\":\"${result}\"},\"compare\":{\"result\":\"skipped\"}}" \
      KIND='' VERSION='' SOURCE_TAG='' RELEASE_URL='' CHANGES="${TEST_ROOT}/none" run bash "$NOTIFY_SH"
    [ "$status" -eq 0 ]
    grep -q '^TITLE .*失敗しました' "$ISSUE"
    grep -qx '@owner' "$ISSUE"
    grep -q '失敗したジョブ: build$' "$ISSUE"
  done
}

@test "a known reason of a failure is included" {
  NEEDS='{"plan":{"result":"failure"}}' KIND='' RELEASE_URL='' PROBLEM='git push origin "0.2.1^{commit}:refs/heads/released"' run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  grep -qF '原因: git push origin "0.2.1^{commit}:refs/heads/released"' "$ISSUE"
}

@test "a failure after the decision 'none' is still reported" {
  NEEDS='{"compare":{"result":"success"},"keep-enabled":{"result":"failure"}}' KIND=none RELEASE_URL='' run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  grep -q '失敗したジョブ: keep-enabled' "$ISSUE"
}

@test "a release that was decided but not created, or an unknown decision, is a failure" {
  RELEASE_URL='' run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  grep -q '^TITLE .*失敗しました' "$ISSUE"
  rm "$ISSUE"
  KIND='' run bash "$NOTIFY_SH"
  grep -q '^TITLE .*失敗しました' "$ISSUE"
}

@test "a dry run prints the notification and opens no issue, also for a failure" {
  DRY_RUN=true RELEASE_URL='' run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  [[ "$output" == *"dry run: この通知は送信していません"* ]]
  [[ "$output" == *"0.2.2 を公開しました"* ]]
  NEEDS='{"build":{"result":"failure"}}' DRY_RUN=true run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  [[ "$output" == *"失敗しました"* ]]
  [ ! -e "$ISSUE" ]
}

@test "the script fails when the issue cannot be opened, or the results are unreadable" {
  GH_FAIL=1 run bash "$NOTIFY_SH"
  [ "$status" -ne 0 ]
  NEEDS='not json' run bash "$NOTIFY_SH"
  [ "$status" -ne 0 ]
}

# decision <targets> <pending>: JSON lists of overrides.
decision() {
  export VULNERABILITIES="${TEST_ROOT}/decision.json" TRIGGER=weekly
  jq -n "def v: {id: \"CVE-2026-0001\", usns: [], kind: \"ubuntu\", package: \"openssl\", installed: \"1\", fixed: \"2\", priority: \"high\", cvss: 9.8} + .;
    {targets: ($1 | map(v)), pending: ($2 | map(v))}" > "$VULNERABILITIES"
}

@test "weekly: a release lists what it fixes and what is left, with a marker for what is left" {
  decision '[{}]' '[{id: "CVE-2026-0002", fixed: null, reason: "no-fix"}]'
  run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  grep -q '^TITLE .*0.2.2 を公開しました（週次' "$ISSUE"
  grep -q '修正版のある緊急の脆弱性が見つかったため' "$ISSUE"
  grep -q '^| \[CVE-2026-0001\].* | 1 | 2 |$' "$ISSUE"
  grep -q '^| \[CVE-2026-0002\].* | 1 | なし |$' "$ISSUE"
  grep -qx '<!-- vivarium-vulnerabilities pending CVE-2026-0002@openssl -->' "$ISSUE"
  [ "$(grep -c 'vivarium-vulnerabilities' "$ISSUE")" -eq 1 ]
}

@test "weekly: a draft has a marker for the vulnerabilities it waits for" {
  decision '[{reason: null}]' '[]'
  KIND=draft run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  grep -q '新しいメジャーにしか無い、緊急の脆弱性' "$ISSUE"
  grep -qx '<!-- vivarium-vulnerabilities draft CVE-2026-0001@openssl -->' "$ISSUE"
}

@test "weekly: a vulnerability without a fix is reported although nothing is released" {
  decision '[]' '[{fixed: null, reason: "no-fix"}]'
  KIND=none RELEASE_URL='' run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  grep -q '^TITLE .*修正版の無い緊急の脆弱性' "$ISSUE"
  grep -qx '<!-- vivarium-vulnerabilities pending CVE-2026-0001@openssl -->' "$ISSUE"
}

@test "weekly: nothing urgent and nothing new: no issue" {
  decision '[]' '[]'
  KIND=none RELEASE_URL='' run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  [ ! -e "$ISSUE" ]
}

@test "weekly: a warning is reported alone, and together with another result" {
  decision '[]' '[]'
  WARNING='第 1 段の失敗' KIND=none RELEASE_URL='' run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  grep -q '^TITLE .*一部が失敗しました' "$ISSUE"
  grep -q '注意: 第 1 段の失敗' "$ISSUE"
  rm "$ISSUE"
  decision '[{}]' '[]'
  WARNING='第 1 段の失敗' run bash "$NOTIFY_SH"
  grep -q '^TITLE .*公開しました' "$ISSUE"
  grep -q '注意: 第 1 段の失敗' "$ISSUE"
}

@test "weekly: a failure has no marker, so that the next check reports again" {
  decision '[{}]' '[{id: "CVE-2026-0002", fixed: null, reason: "no-fix"}]'
  NEEDS='{"verify":{"result":"failure"}}' RELEASE_URL='' run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  grep -q '^TITLE .*失敗しました' "$ISSUE"
  ! grep -q 'vivarium-vulnerabilities' "$ISSUE"
}

@test "weekly: a finding to look at again is named, and its marker has the version" {
  decision '[]' '[{fixed: null, reason: "no-fix", installed: "1.2~u", recheck: true}]'
  KIND=none RELEASE_URL='' run bash "$NOTIFY_SH"
  [ "$status" -eq 0 ]
  grep -q '^- CVE-2026-0001（`openssl` 1.2~u）$' "$ISSUE"
  grep -qx '<!-- vivarium-vulnerabilities pending CVE-2026-0001@openssl@1.2~u -->' "$ISSUE"
}
