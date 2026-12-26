#!/usr/bin/env bats
# Tests for scripts/plan-auto-release.sh. gh is replaced by a stub.

PLAN_SH="${BATS_TEST_DIRNAME}/../scripts/plan-auto-release.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  mkdir "${TEST_ROOT}/bin"
  export PATH="${TEST_ROOT}/bin:${PATH}" GH_REPO=owner/repo
}

teardown() {
  rm -rf "$TEST_ROOT"
}

next() {
  run bash -c "source '${PLAN_SH}'; printf '%b' '$1' | next_version"
}

@test "next_version increments Z of the highest tag, compared as numbers" {
  next '0.2.0\n0.2.10\n0.2.9\n0.1.99\n'
  [ "$status" -eq 0 ]
  [ "$output" = "0.2.11" ]

  next '0.9.9\n0.10.0\n'
  [ "$output" = "0.10.1" ]
}

@test "next_version ignores tags that are not X.Y.Z" {
  next 'v9.0.0\n0.2.1\n1.0\n1.0.0-rc1\nlatest\n01.0.0\n'
  [ "$status" -eq 0 ]
  [ "$output" = "0.2.2" ]
}

@test "next_version fails without an X.Y.Z tag" {
  next 'v1.0.0\n'
  [ "$status" -ne 0 ]
  next ''
  [ "$status" -ne 0 ]
}

@test "the plan uses the latest published release, and the highest tag for the version" {
  # 0.3.0 has a tag, but is not published yet.
  cat > "${TEST_ROOT}/bin/gh" <<'STUB'
#!/bin/sh
case "$*" in
  *releases/latest*) echo 0.2.1 ;;
  *commits/refs/tags/0.2.1*) echo 165e2e6b131754d94ae9acb6d943d1be5deee0c2 ;;
  *matching-refs/heads/released*) echo "${RELEASED-165e2e6b131754d94ae9acb6d943d1be5deee0c2}" ;;
  *matching-refs/tags*) printf '0.2.0\n0.2.1\n0.3.0\n' ;;
  *) exit 1 ;;
esac
STUB
  chmod +x "${TEST_ROOT}/bin/gh"
  run bash "$PLAN_SH"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'source_tag=0.2.1\nsource_commit=165e2e6b131754d94ae9acb6d943d1be5deee0c2\nversion=0.3.1')" ]

  # The branch released is behind, or does not exist.
  for RELEASED in a18c865ae4bca9d02dbf9a103c4aa02acacd224c ''; do
    export RELEASED
    run bash "$PLAN_SH"
    [ "$status" -ne 0 ]
    [[ "$output" == *'problem='*'git push origin "0.2.1^{commit}:refs/heads/released"'* ]]
    [[ "$output" != *"version="* ]]
  done
}

@test "a docker_major that is not a major version is refused before GitHub is read" {
  printf '#!/bin/sh\necho called >> "%s"\nexit 1\n' "${TEST_ROOT}/log" > "${TEST_ROOT}/bin/gh"
  chmod +x "${TEST_ROOT}/bin/gh"
  for bad in 0.2.2 v29 29.1 0; do
    DOCKER_MAJOR="$bad" run bash "$PLAN_SH"
    [ "$status" -ne 0 ]
    [[ "$output" == *"docker_major must be empty or a docker-ce major version"* ]]
    [ ! -e "${TEST_ROOT}/log" ]
  done
}

@test "the plan accepts a docker_major, and an empty one" {
  printf '#!/bin/sh\ncase "$*" in *latest*) echo 0.2.1 ;; *commits*|*heads/released*) echo 165e2e6b131754d94ae9acb6d943d1be5deee0c2 ;; *) echo 0.2.1 ;; esac\n' \
    > "${TEST_ROOT}/bin/gh"
  chmod +x "${TEST_ROOT}/bin/gh"
  for good in '' 29; do
    DOCKER_MAJOR="$good" run bash "$PLAN_SH"
    [ "$status" -eq 0 ]
    [[ "$output" == *"version=0.2.2"* ]]
  done
}

@test "the plan fails when GitHub cannot be read" {
  printf '#!/bin/sh\nexit 1\n' > "${TEST_ROOT}/bin/gh"
  chmod +x "${TEST_ROOT}/bin/gh"
  run bash "$PLAN_SH"
  [ "$status" -ne 0 ]
  [[ "$output" != *"version="* ]]
}
