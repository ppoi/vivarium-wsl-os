#!/usr/bin/env bash
# Create an automated release or draft, then delete the older automated drafts.
#
# Usage: publish-auto-release.sh <kind> <version> <commit> <notes file> <artifact directory>
#   kind    release: publish. draft: leave it as a draft for a person to accept and publish.
#   commit  must be on the branch "released" (see scripts/plan-auto-release.sh): GITHUB_TOKEN cannot
#           create a release on a commit whose workflow files are on no branch. A tag is not enough.
#   Needs GH_REPO, GH_TOKEN (contents: write), and RUN_KEY (unique for each run attempt).
#
# The release is always created as a draft with its files, and published as the last step. GitHub
# creates the tag when a draft is published, so a failure before that leaves neither a tag nor a
# release: the draft made by this run is deleted on exit.
#
# Automated drafts are recognized by a marker in the body and by their author. Drafts made by a
# person or by release.yml have no marker and are never deleted, nor are published releases.

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/plan-auto-release.sh
source "${SCRIPT_DIR}/plan-auto-release.sh"

MARKER="<!-- vivarium-auto-release"
AUTHOR="github-actions[bot]"
CREATED=""
TMP=""

log() {
  printf '[publish-auto-release] %s\n' "$*"
}

die() {
  printf '[publish-auto-release] error: %s\n' "$*" >&2
  exit 1
}

# select_auto_drafts: read release objects (JSON, one or more arrays) on stdin and print the IDs
# of the automated drafts.
select_auto_drafts() {
  jq -r --arg marker "$MARKER" --arg author "$AUTHOR" \
    '.[] | select(.draft == true and .author.login == $author and ((.body // "") | contains($marker))) | .id'
}

# select_run_drafts <run key>: like select_auto_drafts, limited to the drafts of one run.
select_run_drafts() {
  jq -r --arg marker "${MARKER} run=${1} -->" --arg author "$AUTHOR" \
    '.[] | select(.draft == true and .author.login == $author and ((.body // "") | contains($marker))) | .id'
}

list_releases() {
  gh api --paginate "repos/${GH_REPO}/releases?per_page=100"
}

# find_run_drafts <run key>: IDs of the drafts of one run. A new draft can take a moment to appear
# in the list, so an empty result is retried.
find_run_drafts() {
  local releases ids attempt
  for attempt in 1 2 3 4 5; do
    releases="$(list_releases)" || return 1
    ids="$(select_run_drafts "$1" <<<"$releases")"
    [[ -z "$ids" ]] || break
    [[ "$attempt" == 5 ]] || sleep "${RETRY_DELAY:-3}"
  done
  printf '%s\n' "$ids"
}

# check_version_free <version>: the version is still the next one. A tag pushed since the version
# was decided makes this fail.
check_version_free() {
  local tags next
  tags="$(list_tags)" || die "could not list the tags"
  next="$(next_version <<<"$tags")" || die "there is no X.Y.Z tag"
  [[ "$next" == "$1" ]] || die "version ${1} is no longer the next one (now ${next}); run the workflow again"
}

# check_artifacts <directory> <version>: exactly the four release files, and a matching checksum.
check_artifacts() {
  local dir="$1" stem="vivarium-wsl-${2}-ubuntu-26.04-amd64" expected actual
  expected="$(printf '%s\n' build-metadata.json "${stem}.spdx.json" "${stem}.tar.gz" "${stem}.tar.gz.sha256" | sort)"
  actual="$(find "$dir" -mindepth 1 -printf '%P\n' | sort)"
  [[ "$actual" == "$expected" ]] || die "unexpected release files: ${actual//$'\n'/, }"
  (cd "$dir" && sha256sum --check --status "${stem}.tar.gz.sha256") || die "SHA-256 of the archive does not match"
}

# delete_drafts <id>...: delete each release that is still a draft. A failure is only a warning,
# because the new release already exists.
delete_drafts() {
  local id
  for id in "$@"; do
    if [[ "$(gh api "repos/${GH_REPO}/releases/${id}" --jq '.draft')" == "true" ]] \
      && gh api --method DELETE "repos/${GH_REPO}/releases/${id}" >/dev/null; then
      log "deleted the older automated draft ${id}"
    else
      printf '::warning::could not delete the older automated draft %s\n' "$id"
    fi
  done
}

cleanup() {
  local rc=$? id ids
  if [[ $rc -ne 0 && -n "$CREATED" ]]; then
    # Look the draft up again: the creation can fail after GitHub has stored the draft.
    if ids="$(find_run_drafts "$RUN_KEY")"; then
      for id in $ids; do
        log "removing the draft ${id} of this failed run"
        gh api --method DELETE "repos/${GH_REPO}/releases/${id}" >/dev/null \
          || printf '::error::could not delete the draft %s\n' "$id"
      done
    else
      printf '::error::could not look for a draft left by this run\n'
    fi
  fi
  if [[ -n "$TMP" ]]; then
    rm -rf -- "$TMP"
  fi
  exit "$rc"
}

main() {
  [[ $# -eq 5 ]] || die "usage: publish-auto-release.sh <kind> <version> <commit> <notes file> <artifact directory>"
  local kind="$1" version="$2" commit="$3" notes="$4" dir="$5"
  [[ "$kind" == release || "$kind" == draft ]] || die "unknown kind: ${kind}"
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version must be X.Y.Z: ${version}"
  [[ "$commit" =~ ^[0-9a-f]{40,64}$ ]] || die "invalid commit: ${commit}"
  [[ -s "$notes" ]] || die "missing or empty notes: ${notes}"
  [[ -n "${GH_REPO:-}" ]] || die "GH_REPO is not set"
  [[ "${RUN_KEY:-}" =~ ^[0-9]+-[0-9]+$ ]] || die "RUN_KEY must be <run id>-<attempt>"

  check_artifacts "$dir" "$version"
  check_version_free "$version"

  local releases old_drafts id tag_commit
  local -a old_ids
  releases="$(list_releases)" || die "could not list the releases"
  old_drafts="$(select_auto_drafts <<<"$releases")"
  mapfile -t old_ids < <(printf '%s' "${old_drafts:+${old_drafts}$'\n'}")

  TMP="$(mktemp -d)"
  trap cleanup EXIT
  { cat "$notes"; printf '\n%s run=%s -->\n' "$MARKER" "$RUN_KEY"; } > "${TMP}/notes.md"

  log "creating the draft ${version} on ${commit}"
  CREATED=1
  gh release create "$version" "$dir"/* --draft --target "$commit" --title "$version" \
    --notes-file "${TMP}/notes.md" >/dev/null || die "could not create the draft"
  id="$(find_run_drafts "$RUN_KEY")" || die "could not list the releases"
  [[ "$id" =~ ^[0-9]+$ ]] || die "could not find the created draft"
  [[ "$(gh api "repos/${GH_REPO}/releases/${id}" --jq '[.assets[] | select(.state == "uploaded")] | length')" == 4 ]] \
    || die "the draft does not have the four release files"

  if [[ "$kind" == release ]]; then
    check_version_free "$version"
    log "publishing ${version}"
    gh api --method PATCH "repos/${GH_REPO}/releases/${id}" -F draft=false -f make_latest=true >/dev/null \
      || die "could not publish ${version}"
    tag_commit="$(gh api "repos/${GH_REPO}/commits/refs/tags/${version}" --jq '.sha')" \
      || die "${version} was published, but its tag could not be read"
    [[ "$tag_commit" == "$commit" ]] || die "${version} was published, but its tag points at ${tag_commit}"
  fi

  delete_drafts "${old_ids[@]}"
  log "done: ${kind} ${version}"
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    printf 'url=%s\n' "$(gh api "repos/${GH_REPO}/releases/${id}" --jq '.html_url')" >> "$GITHUB_OUTPUT"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
