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
  unset ADVISORIES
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
