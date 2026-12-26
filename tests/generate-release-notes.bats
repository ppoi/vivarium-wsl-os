#!/usr/bin/env bats
# Tests for scripts/generate-release-notes.sh.

NOTES_SH="${BATS_TEST_DIRNAME}/../scripts/generate-release-notes.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  CHANGES="${TEST_ROOT}/changes.tsv"
  CHECKSUM="${TEST_ROOT}/a.sha256"
  printf 'libc6\t2.43-1\t2.43-2\nnew-pkg\t-\t1.0\nold-pkg\t1.0\t-\n' > "$CHANGES"
  echo 'abc123  vivarium-wsl-0.2.2-ubuntu-26.04-amd64.tar.gz' > "$CHECKSUM"
  unset ADVISORIES RUN_URL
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

@test "advisories are listed as links" {
  ADVISORIES=$'CVE-2026-12345 USN-1234-1\nCVE-2026-0001' run bash "$NOTES_SH" release weekly 0.2.2 0.2.1 "$CHANGES" "$CHECKSUM"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[CVE-2026-12345](https://ubuntu.com/security/CVE-2026-12345)"* ]]
  [[ "$output" == *"[USN-1234-1](https://ubuntu.com/security/notices/USN-1234-1)"* ]]
  [[ "$output" == *"[CVE-2026-0001]"* ]]
}

@test "text that is not an identifier is refused" {
  for bad in 'CVE-2026-12345](https://evil.invalid)' '$(id)' '@someone' '<!--'; do
    ADVISORIES="$bad" run bash "$NOTES_SH" release weekly 0.2.2 0.2.1 "$CHANGES" "$CHECKSUM"
    [ "$status" -ne 0 ]
    [[ "$output" == *"not a CVE or USN identifier"* ]]
  done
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
