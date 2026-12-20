#!/usr/bin/env bats
# Tests for scripts/scan-repo-secrets.sh. Each test builds a throwaway git repository with a fake
# secret; nothing is pushed. Needs git and gitleaks on PATH (installed by build-tools).
#
# The fake secret is assembled at run time, so this file never holds it whole and the repository
# scan does not report it (#30).

SCAN_SH="${BATS_TEST_DIRNAME}/../scripts/scan-repo-secrets.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  REPO="${TEST_ROOT}/repo"
  git init -q -b main "$REPO"
  git -C "$REPO" config user.name "test"
  git -C "$REPO" config user.email "test@example.invalid"
  git -C "$REPO" config commit.gpgsign false
  commit_file README.md "test repository"
  BASE="$(git -C "$REPO" rev-parse HEAD)"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

# fake_secret_line: a line that the gitleaks default rules report (generic-api-key).
fake_secret_line() {
  local name="aws_secret_access""_key"
  local value="wJalrXUtnFEMI""K7MDENGbPxRfi""CYzaZ9Q3nX8Lpd"
  printf '%s = "%s"' "$name" "$value"
}

# commit_file <path> <content>: write a file in the test repository and commit it.
commit_file() {
  printf '%s\n' "$2" > "${REPO}/$1"
  git -C "$REPO" add "$1"
  git -C "$REPO" commit -q -m "add $1"
}

@test "a range without secrets passes" {
  commit_file notes.txt "nothing secret here"
  run bash "$SCAN_SH" "$BASE" HEAD "$REPO"
  [ "$status" -eq 0 ]
  [[ "$output" == *"1 commit(s)"* ]]
  [[ "$output" == *"no secrets found"* ]]
}

@test "a commit that adds a secret fails" {
  commit_file creds.txt "$(fake_secret_line)"
  commit_file notes.txt "a later commit"
  run bash "$SCAN_SH" "$BASE" HEAD "$REPO"
  [ "$status" -ne 0 ]
  [[ "$output" == *"gitleaks reported findings"* ]]
}

@test "a secret before the base commit is outside the range" {
  commit_file creds.txt "$(fake_secret_line)"
  local new_base
  new_base="$(git -C "$REPO" rev-parse HEAD)"
  commit_file notes.txt "nothing secret here"
  run bash "$SCAN_SH" "$new_base" HEAD "$REPO"
  [ "$status" -eq 0 ]
}

@test "an inline gitleaks:allow comment does not hide a secret" {
  commit_file creds.txt "$(fake_secret_line) # gitleaks:allow"
  run bash "$SCAN_SH" "$BASE" HEAD "$REPO"
  [ "$status" -ne 0 ]
  [[ "$output" == *"gitleaks reported findings"* ]]
}

@test "a .gitleaksignore added to the repository does not hide a secret" {
  commit_file creds.txt "$(fake_secret_line)"
  # Take the finding's fingerprint, and check that gitleaks itself honours it from the working
  # directory, so that the script's refusal below is meaningful.
  gitleaks git "$REPO" --log-opts "${BASE}..HEAD" --no-banner --exit-code 0 \
    --report-format json --report-path "${TEST_ROOT}/report.json"
  jq -r '.[].Fingerprint' "${TEST_ROOT}/report.json" > "${TEST_ROOT}/fingerprints"
  [ -s "${TEST_ROOT}/fingerprints" ]
  cp "${TEST_ROOT}/fingerprints" "${REPO}/.gitleaksignore"
  run bash -c "cd '${REPO}' && gitleaks git . --log-opts '${BASE}..HEAD' --no-banner --exit-code 1"
  [ "$status" -eq 0 ]

  # Untracked in the working tree.
  run bash -c "cd '${REPO}' && bash '${SCAN_SH}' '${BASE}' HEAD ."
  [ "$status" -ne 0 ]
  [[ "$output" == *".gitleaksignore is not allowed"* ]]

  # Committed.
  git -C "$REPO" add .gitleaksignore
  git -C "$REPO" commit -q -m "add .gitleaksignore"
  run bash -c "cd '${REPO}' && bash '${SCAN_SH}' '${BASE}' HEAD ."
  [ "$status" -ne 0 ]
  [[ "$output" == *".gitleaksignore is not allowed"* ]]
}

@test "a .gitleaksignore in a subdirectory is refused" {
  mkdir -p "${REPO}/sub"
  commit_file sub/.gitleaksignore "0000:file:rule:1"
  run bash "$SCAN_SH" "$BASE" HEAD "$REPO"
  [ "$status" -ne 0 ]
  [[ "$output" == *".gitleaksignore is not allowed (it would hide findings): sub/.gitleaksignore"* ]]
}

@test "an unknown commit is refused" {
  run bash "$SCAN_SH" 0000000000000000000000000000000000000000 HEAD "$REPO"
  [ "$status" -eq 1 ]
  [[ "$output" == *"commit not found"* ]]
}

@test "the script requires a base and a head commit" {
  run bash "$SCAN_SH" "$BASE"
  [ "$status" -eq 1 ]
  [[ "$output" == *"usage:"* ]]
}
