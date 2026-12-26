#!/usr/bin/env bats
# Tests for scripts/generate-release-notes.sh.

NOTES_SH="${BATS_TEST_DIRNAME}/../scripts/generate-release-notes.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  CHANGES="${TEST_ROOT}/changes.tsv"
  CHECKSUM="${TEST_ROOT}/a.sha256"
  printf 'libc6\t2.43-1\t2.43-2\nnew-pkg\t-\t1.0\nold-pkg\t1.0\t-\n' > "$CHANGES"
  echo 'abc123  vivarium-wsl-0.2.2-ubuntu-26.04-amd64.tar.gz' > "$CHECKSUM"
  unset VULNERABILITIES RUN_URL
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "a release states the trigger, the versions, and that WSL acceptance was not done" {
  RUN_URL=https://example.invalid/run/1 run bash "$NOTES_SH" release monthly 0.2.2 0.2.1 "$CHANGES" "$CHECKSUM"
  [ "$status" -eq 0 ]
  [[ "$output" == *"契機: 月次のパッケージ更新"* ]]
  [[ "$output" == *"実機受入は未実施"*"自動で公開しました"* ]]
  [[ "$output" == *"https://example.invalid/run/1"* ]]
  [[ "$output" == *'| `libc6` | 2.43-1 | 2.43-2 |'* ]]
  [[ "$output" == *'| `new-pkg` | （追加） | 1.0 |'* ]]
  [[ "$output" == *'| `old-pkg` | 1.0 | （削除） |'* ]]
  [[ "$output" == *'`abc123`'* ]]
  [[ "$output" != *"対象の脆弱性"* ]]
}

@test "a draft asks for WSL acceptance before publishing" {
  run bash "$NOTES_SH" draft manual 0.2.2 0.2.1 "$CHANGES" "$CHECKSUM"
  [ "$status" -eq 0 ]
  [[ "$output" == *"実機受入は未実施"*"公開の前に"* ]]
}

# decision <target overrides (jq object)>
decision() {
  jq -n "{pending: [], targets: [{id: \"CVE-2026-12345\", usns: [\"USN-1234-1\"], kind: \"ubuntu\", package: \"openssl\", installed: \"3.5-1\",
    fixed: \"3.5-2\", priority: \"high\", cvss: 9.8} + $1]}" > "${TEST_ROOT}/decision.json"
}

@test "vulnerabilities are listed with the package, the versions, the severity, and links" {
  decision '{}'
  VULNERABILITIES="${TEST_ROOT}/decision.json" run bash "$NOTES_SH" release weekly 0.2.2 0.2.1 "$CHANGES" "$CHECKSUM"
  [ "$status" -eq 0 ]
  [[ "$output" == *"## 対象の脆弱性"* ]]
  [[ "$output" == *'| [CVE-2026-12345](https://ubuntu.com/security/CVE-2026-12345) | [USN-1234-1](https://ubuntu.com/security/notices/USN-1234-1) | CVSS 9.8、Ubuntu: high | `openssl` | 3.5-1 | 3.5-2 |'* ]]
}

@test "unexpected text in the list of vulnerabilities is refused" {
  for bad in '{id: "CVE-2026-12345](https://evil.invalid)"}' '{id: "@someone"}' '{usns: ["<!--"]}' '{package: "a|b"}' '{fixed: "`x`"}' '{cvss: "9.8"}'; do
    decision "$bad"
    VULNERABILITIES="${TEST_ROOT}/decision.json" run bash "$NOTES_SH" release weekly 0.2.2 0.2.1 "$CHANGES" "$CHECKSUM"
    [ "$status" -ne 0 ]
    [[ "$output" == *"unexpected value"* ]]
  done
}

@test "a list without a vulnerability, or a missing one, is refused" {
  echo '{"targets": [], "pending": []}' > "${TEST_ROOT}/decision.json"
  VULNERABILITIES="${TEST_ROOT}/decision.json" run bash "$NOTES_SH" release weekly 0.2.2 0.2.1 "$CHANGES" "$CHECKSUM"
  [ "$status" -ne 0 ]
  VULNERABILITIES="${TEST_ROOT}/missing" run bash "$NOTES_SH" release weekly 0.2.2 0.2.1 "$CHANGES" "$CHECKSUM"
  [ "$status" -ne 0 ]
}

@test "an unknown kind or trigger is refused, and no change is stated" {
  run bash "$NOTES_SH" other monthly 0.2.2 0.2.1 "$CHANGES" "$CHECKSUM"
  [ "$status" -ne 0 ]
  run bash "$NOTES_SH" draft other 0.2.2 0.2.1 "$CHANGES" "$CHECKSUM"
  [ "$status" -ne 0 ]

  : > "$CHANGES"
  run bash "$NOTES_SH" draft manual 0.2.2 0.2.1 "$CHANGES" "$CHECKSUM"
  [ "$status" -eq 0 ]
  [[ "$output" == *"パッケージの変更はありません"* ]]
}
