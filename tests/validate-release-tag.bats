#!/usr/bin/env bats
# Tests for scripts/validate-release-tag.sh, run against a temporary repository.

VALIDATE_SH="${BATS_TEST_DIRNAME}/../scripts/validate-release-tag.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  REPO="${TEST_ROOT}/repo"
  mkdir "$REPO"
  cd "$REPO"
  git init -q -b main
  git -c user.name=test -c user.email=test@example.invalid commit -q --allow-empty -m "first"
  FIRST="$(git rev-parse HEAD)"
  git -c user.name=test -c user.email=test@example.invalid commit -q --allow-empty -m "second"
  # origin/main is simulated by a ref at the second commit.
  git update-ref refs/remotes/origin/main HEAD
  git tag 0.1.0 HEAD
}

teardown() {
  cd /
  rm -rf "$TEST_ROOT"
}

@test "a tag X.Y.Z on a commit reachable from origin/main is valid" {
  run bash "$VALIDATE_SH" 0.1.0
  [ "$status" -eq 0 ]
  [[ "$output" == *"tag 0.1.0 is valid"* ]]
}

@test "a tag with a leading v is refused" {
  git tag v0.1.1 HEAD
  run bash "$VALIDATE_SH" v0.1.1
  [ "$status" -ne 0 ]
  [[ "$output" == *"must be X.Y.Z"* ]]
}

@test "a tag that does not exist is refused" {
  run bash "$VALIDATE_SH" 9.9.9
  [ "$status" -ne 0 ]
  [[ "$output" == *"tag does not exist"* ]]
}

@test "a tag on a commit that is not on origin/main is refused" {
  git -c user.name=test -c user.email=test@example.invalid checkout -q -b side "$FIRST"
  git -c user.name=test -c user.email=test@example.invalid commit -q --allow-empty -m "side"
  git tag 0.2.0 HEAD
  run bash "$VALIDATE_SH" 0.2.0
  [ "$status" -ne 0 ]
  [[ "$output" == *"not on origin/main"* ]]
}

@test "missing origin/main is refused" {
  git update-ref -d refs/remotes/origin/main
  run bash "$VALIDATE_SH" 0.1.0
  [ "$status" -ne 0 ]
  [[ "$output" == *"origin/main is not available"* ]]
}
