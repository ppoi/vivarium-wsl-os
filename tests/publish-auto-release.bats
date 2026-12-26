#!/usr/bin/env bats
# Tests for scripts/publish-auto-release.sh. gh is replaced by a stub that keeps releases and tags
# in files, and creates the tag when a draft is published, as GitHub does.

PUBLISH_SH="${BATS_TEST_DIRNAME}/../scripts/publish-auto-release.sh"
COMMIT=165e2e6b131754d94ae9acb6d943d1be5deee0c2

setup() {
  TEST_ROOT="$(mktemp -d)"
  export STATE="${TEST_ROOT}/state"
  mkdir "${TEST_ROOT}/bin" "$STATE" "${TEST_ROOT}/release"
  export PATH="${TEST_ROOT}/bin:${PATH}" GH_REPO=owner/repo RUN_KEY=100-1 RETRY_DELAY=0
  export GITHUB_OUTPUT="${TEST_ROOT}/output" FAIL_ON=""
  printf '0.2.0\n0.2.1\n' > "${STATE}/tags"

  # 1: published. 2: older automated draft. 3: draft of a person with a copied body.
  # 4: draft of release.yml. 5: automated draft that a person has published.
  jq -n '[
    {id: 1, tag_name: "0.2.1", draft: false, author: {login: "ppoi"}, body: "x"},
    {id: 2, tag_name: "0.2.2", draft: true, author: {login: "github-actions[bot]"}, body: "x\n<!-- vivarium-auto-release run=50-1 -->"},
    {id: 3, tag_name: "0.3.0", draft: true, author: {login: "ppoi"}, body: "<!-- vivarium-auto-release run=50-1 -->"},
    {id: 4, tag_name: "0.3.1", draft: true, author: {login: "github-actions[bot]"}, body: "Draft built from tag 0.3.1."},
    {id: 5, tag_name: "0.2.0", draft: false, author: {login: "github-actions[bot]"}, body: "<!-- vivarium-auto-release run=40-1 -->"}
  ]' > "${STATE}/releases.json"

  local stem="vivarium-wsl-0.2.2-ubuntu-26.04-amd64"
  echo archive > "${TEST_ROOT}/release/${stem}.tar.gz"
  (cd "${TEST_ROOT}/release" && sha256sum "${stem}.tar.gz" > "${stem}.tar.gz.sha256")
  echo '{}' > "${TEST_ROOT}/release/${stem}.spdx.json"
  echo '{}' > "${TEST_ROOT}/release/build-metadata.json"
  echo notes > "${TEST_ROOT}/notes.md"

  cat > "${TEST_ROOT}/bin/gh" <<'STUB'
#!/usr/bin/env bash
set -eu
R="${STATE}/releases.json"
save() { cat > "${R}.new"; mv "${R}.new" "$R"; }
args="$*"
echo "$args" >> "${STATE}/log"
case "$args" in
  "release create "*)
    [[ " $args " == *" --draft "* ]] || { echo "not a draft" >&2; exit 1; }
    tag="$3"; assets=0; notes=""; target=""
    shift 3
    while [ $# -gt 0 ]; do
      case "$1" in
        --draft) ;;
        --target) target="$2"; shift ;;
        --title) shift ;;
        --notes-file) notes="$(cat "$2")"; shift ;;
        *) assets=$((assets + 1)) ;;
      esac
      shift
    done
    [ "$FAIL_ON" != upload ] || assets=1
    jq --arg t "$tag" --arg b "$notes" --arg c "$target" --argjson n "$assets" \
      '. + [{id: 9, tag_name: $t, draft: true, target_commitish: $c, author: {login: "github-actions[bot]"}, body: $b, html_url: "https://example.invalid/9", assets: [range($n) | {state: "uploaded"}]}]' "$R" | save
    [ "$FAIL_ON" != upload ] || exit 1
    # Someone pushes a tag while the files are uploaded.
    [ "$FAIL_ON" != race ] || echo 0.2.2 >> "${STATE}/tags"
    ;;
  *"--method PATCH "*)
    [ "$FAIL_ON" != publish ] || exit 1
    jq -r '.[] | select(.id == 9) | .tag_name' "$R" >> "${STATE}/tags"
    jq 'map(if .id == 9 then .draft = false else . end)' "$R" | save ;;
  *"--method DELETE "*)
    [ "$FAIL_ON" != delete ] || exit 1
    jq --argjson id "${args##*/}" 'map(select(.id != $id))' "$R" | save ;;
  *matching-refs/tags*) cat "${STATE}/tags" ;;
  *commits/refs/tags/*) jq -r '.[] | select(.id == 9) | .target_commitish' "$R" ;;
  *"releases?per_page"*) cat "$R" ;;
  *"/releases/"*)
    id="$(sed -E 's|.*/releases/([0-9]+).*|\1|' <<<"$args")"
    jq -r --argjson id "$id" ".[] | select(.id == \$id) | ${args##*--jq }" "$R" ;;
  *) echo "unexpected gh call: $args" >&2; exit 1 ;;
esac
STUB
  chmod +x "${TEST_ROOT}/bin/gh"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

publish() {
  run bash "$PUBLISH_SH" "$1" "${2:-0.2.2}" "$COMMIT" "${TEST_ROOT}/notes.md" "${TEST_ROOT}/release"
}

ids() {
  jq -c 'map(.id)' "${STATE}/releases.json"
}

# absent <pattern> <file>: "! grep" does not fail a bats test unless it is the last command.
absent() {
  if [ -e "$2" ] && grep -q -- "$1" "$2"; then
    echo "found: $1"
    return 1
  fi
}

@test "a release is published on the given commit, and only the older automated draft is deleted" {
  publish release
  [ "$status" -eq 0 ]
  [ "$(ids)" = "[1,3,4,5,9]" ]
  [ "$(jq -c '.[] | select(.id == 9) | [.draft, .tag_name, .target_commitish]' "${STATE}/releases.json")" = "[false,\"0.2.2\",\"${COMMIT}\"]" ]
  grep -qx 0.2.2 "${STATE}/tags"
  grep -qx 'url=https://example.invalid/9' "$GITHUB_OUTPUT"
}

@test "a draft stays a draft and makes no tag" {
  publish draft
  [ "$status" -eq 0 ]
  [ "$(ids)" = "[1,3,4,5,9]" ]
  [ "$(jq '.[] | select(.id == 9) | .draft' "${STATE}/releases.json")" = true ]
  absent '^0.2.2$' "${STATE}/tags"
}

@test "a failed upload, publication, or a tag taken meanwhile leaves no release and keeps the older draft" {
  for FAIL_ON in upload publish race; do
    export FAIL_ON
    printf '0.2.0\n0.2.1\n' > "${STATE}/tags"
    publish release
    [ "$status" -ne 0 ]
    [ "$(ids)" = "[1,2,3,4,5]" ]
    if [ "$FAIL_ON" != race ]; then absent '^0.2.2$' "${STATE}/tags"; fi
    if [ "$FAIL_ON" != publish ]; then absent 'method PATCH' "${STATE}/log"; fi
    rm "${STATE}/log"
  done
}

@test "a version that is no longer the next one is refused before anything is created" {
  echo 0.2.2 >> "${STATE}/tags"
  publish release
  [ "$status" -ne 0 ]
  [[ "$output" == *"no longer the next one (now 0.2.3)"* ]]
  absent 'release create' "${STATE}/log"
}

@test "failing to delete the older draft is a warning: the release exists" {
  export FAIL_ON=delete
  publish release
  [ "$status" -eq 0 ]
  [[ "$output" == *"::warning::could not delete the older automated draft 2"* ]]
}

@test "missing, extra, or altered release files are refused before anything is created" {
  echo x > "${TEST_ROOT}/release/extra"
  publish release
  [ "$status" -ne 0 ]
  rm "${TEST_ROOT}/release/extra"
  echo altered > "${TEST_ROOT}/release/vivarium-wsl-0.2.2-ubuntu-26.04-amd64.tar.gz"
  publish release
  [ "$status" -ne 0 ]
  [[ "$output" == *"SHA-256"* ]]
  rm "${TEST_ROOT}/release/build-metadata.json"
  publish release
  [ "$status" -ne 0 ]
  [ ! -e "${STATE}/log" ]
}

@test "an unknown kind is refused" {
  publish other
  [ "$status" -ne 0 ]
  [ ! -e "${STATE}/log" ]
}
