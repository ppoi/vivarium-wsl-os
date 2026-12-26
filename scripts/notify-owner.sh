#!/usr/bin/env bash
# Tell the repository owner about the result of an automated check, by opening an issue that
# mentions them.
#
# Usage: notify-owner.sh
# Environment:
#   NEEDS       results of the previous jobs: toJSON(needs) of the workflow
#   KIND        none | release | draft: what the check decided; empty when it did not get that far
#   TRIGGER     monthly | weekly
#   VERSION     version of the release or draft
#   SOURCE_TAG  release that was compared
#   RELEASE_URL URL of the release or draft; empty when there is none
#   RUN_URL     link to the workflow run
#   CHANGES     optional: file with the output of scripts/compare-sbom.sh
#   PROBLEM     optional: known reason of a failure, with what to do (scripts/plan-auto-release.sh)
#   VULNERABILITIES  optional: output of scripts/decide-vulnerability-response.sh. Urgent
#               vulnerabilities in "pending" are reported even when there is nothing to release.
#   WARNING     optional: a problem that did not stop the check; reported in any case
#   OWNER       login to mention
#   DRY_RUN     true: print the notification, but do not open an issue
#   GH_REPO, GH_TOKEN (issues: write)
#
# A job that failed or was cancelled, or a result that does not add up, is reported as a failure.
# Nothing is sent when every job succeeded and there was nothing to release or to report.
#
# The issue has a marker with the vulnerabilities it reports. The next checks read it, so that the
# same vulnerability is not reported every week (scripts/decide-vulnerability-response.sh). An issue
# about a failure has no marker, because the check runs again.

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# For format_changes and format_vulnerabilities.
# shellcheck source=scripts/generate-release-notes.sh
source "${SCRIPT_DIR}/generate-release-notes.sh"

DOCS_URL="https://github.com/${GH_REPO:-}/blob/main/docs/release.md"
# Empty when the check failed before they were decided.
VERSION="${VERSION:-}"
SOURCE_TAG="${SOURCE_TAG:-}"

die() {
  printf 'notify-owner: error: %s\n' "$*" >&2
  exit 1
}

# failed_jobs: names of the jobs in NEEDS that failed or were cancelled, one per line.
failed_jobs() {
  jq -r 'to_entries[] | select(.value.result == "failure" or .value.result == "cancelled") | .key' <<<"$NEEDS"
}

# has_vulnerabilities <targets|pending>
has_vulnerabilities() {
  [[ -n "${VULNERABILITIES:-}" && -f "$VULNERABILITIES" ]] \
    && jq -e --arg list "$1" '.[$list] | length > 0' "$VULNERABILITIES" >/dev/null
}

# marker <draft|pending> <targets|pending>: the keys are those of decide-vulnerability-response.sh.
marker() {
  jq -r --arg kind "$1" --arg list "$2" \
    '"<!-- vivarium-vulnerabilities \($kind) \(.[$list] | map("\(.id)@\(.package)" + (if .recheck then "@\(.installed)" else "" end)) | join(" ")) -->"' "$VULNERABILITIES"
}

# outcome: none | release | draft | pending | warning | failure
outcome() {
  local failed
  failed="$(failed_jobs)" || die "NEEDS is not the results of the jobs"
  if [[ -n "$failed" ]]; then
    echo failure
    return 0
  fi
  case "${KIND:-}" in
    none)
      if has_vulnerabilities pending; then echo pending
      elif [[ -n "${WARNING:-}" ]]; then echo warning
      else echo none; fi
      ;;
    release | draft)
      # Without a URL, nothing was created although no job failed.
      if [[ -n "${RELEASE_URL:-}" || "${DRY_RUN:-}" == true ]]; then echo "$KIND"; else echo failure; fi
      ;;
    *) echo failure ;;
  esac
}

trigger_label() {
  case "${TRIGGER:-}" in
    monthly) echo "月次のパッケージ更新チェック" ;;
    weekly) echo "週次の脆弱性チェック" ;;
    *) die "unknown trigger: ${TRIGGER:-}" ;;
  esac
}

# title <outcome>
title() {
  local label
  label="$(trigger_label)"
  case "$1" in
    release) printf '[自動リリース] %s を公開しました（%s）\n' "$VERSION" "$label" ;;
    draft) printf '[自動リリース] %s の受入をお願いします（%s）\n' "$VERSION" "$label" ;;
    pending) printf '[自動リリース] 修正版の無い緊急の脆弱性があります（%s）\n' "$label" ;;
    warning) printf '[自動リリース] %sの一部が失敗しました\n' "$label" ;;
    failure) printf '[自動リリース] %sが失敗しました\n' "$label" ;;
  esac
}

# body <outcome>
body() {
  local label failed found="更新" reason="Docker のメジャーバージョンの変更"
  label="$(trigger_label)"
  if has_vulnerabilities targets; then
    found="修正版のある緊急の脆弱性"
    reason="修正が Docker の新しいメジャーにしか無い、緊急の脆弱性"
  fi
  printf '@%s\n\n' "$OWNER"
  case "$1" in
    release) printf '%sで%sが見つかったため、%s を正式リリースとして公開しました。実機受入は未実施です。\n' "$label" "$found" "$VERSION" ;;
    draft) printf '%sで%sが見つかったため、%s をドラフトで止めました。まだ公開していません。\n' "$label" "$reason" "$VERSION" ;;
    pending) printf '%sで、%s に影響する緊急の脆弱性が見つかりました。修正版がまだ無いため、リリースしていません。\n' "$label" "$SOURCE_TAG" ;;
    warning) printf '%sの一部が失敗しました。残りの確認は終わっていて、新しく報告する緊急の脆弱性はありません。\n' "$label" ;;
    failure) printf '%sが失敗しました。更新の有無は確認できていない可能性があります。\n' "$label" ;;
  esac

  printf '\n- 契機: %s\n' "$label"
  if [[ -n "${RELEASE_URL:-}" ]]; then
    printf -- '- Release: %s\n' "$RELEASE_URL"
  elif [[ "$1" == failure ]]; then
    printf -- '- Release: 作成を確認できていません\n'
  fi
  printf -- '- 実行ログ: %s\n' "$RUN_URL"
  if [[ "$1" == failure ]]; then
    failed="$(failed_jobs | paste -sd ' ')"
    printf -- '- 失敗したジョブ: %s\n' "${failed:-なし（結果に矛盾があります）}"
  fi

  if [[ -n "${WARNING:-}" ]]; then
    printf -- '- 注意: %s\n' "$WARNING"
  fi

  printf '\n## 必要な対応\n\n'
  case "$1" in
    release)
      printf -- '- 必須の対応はありません。確認したら、この Issue をクローズしてください。\n'
      printf -- '- 不具合が見つかった場合は、[ロールバックの手順](%s#5-ロールバック)で前の版に戻してください。\n' "$DOCS_URL"
      ;;
    draft)
      printf '1. ドラフトの成果物で、[受入チェックリスト](%s#3-受入チェックリスト)を実施する。\n' "$DOCS_URL"
      printf '2. 合格したら、Release の本文に受入の結果を書き、Publish する。\n'
      printf '3. この Issue をクローズする。\n'
      printf '\n次の自動リリースが先に作られると、このドラフトは削除されます。\n'
      ;;
    pending)
      printf -- '- 影響を確認し、必要なら回避策をとってください。[通知を受けたときの対応](%s#27-通知を受けたときの対応)の「修正版の無い緊急の脆弱性」を参照してください。\n' "$DOCS_URL"
      printf -- '- 修正版が出ると、週次の脆弱性チェックが自動でリリースします。同じ脆弱性は、修正版が出るまで再び通知しません。\n'
      ;;
    warning)
      printf -- '- 実行ログで原因を確認してください。次の回も続く場合は、原因を直す Issue を登録してください。\n'
      ;;
    failure)
      if [[ -n "${PROBLEM:-}" ]]; then
        printf '原因: %s\n\n' "$PROBLEM"
      fi
      printf '[通知を受けたときの対応](%s#27-通知を受けたときの対応)の「失敗」に従ってください。\n' "$DOCS_URL"
      ;;
  esac

  if has_vulnerabilities targets; then
    printf '\n## 対象の脆弱性\n\n'
    format_vulnerabilities "$VULNERABILITIES" targets
  fi
  if has_vulnerabilities pending; then
    printf '\n## 直っていない緊急の脆弱性\n\n'
    format_vulnerabilities "$VULNERABILITIES" pending
    if jq -e 'any(.pending[]; .recheck)' "$VULNERABILITIES" >/dev/null; then
      printf '\n次の脆弱性は、以前の版では影響が無いと確認して除外していました。パッケージの版が変わったため、もう一度確認してください（[除外の手順](%s#27-通知を受けたときの対応)）。\n\n' "$DOCS_URL"
      jq -r '.pending[] | select(.recheck) | "- \(.id)（`\(.package)` \(.installed)）"' "$VULNERABILITIES"
    fi
  fi
  if [[ -n "${CHANGES:-}" && -f "$CHANGES" ]]; then
    printf '\n## 更新されたパッケージ（%s → %s）\n\n' "$SOURCE_TAG" "$VERSION"
    format_changes "$CHANGES"
  fi
  if [[ "$1" == draft ]] && has_vulnerabilities targets; then
    printf '\n%s\n' "$(marker draft targets)"
  fi
  if [[ "$1" != failure ]] && has_vulnerabilities pending; then
    printf '\n%s\n' "$(marker pending pending)"
  fi
}

main() {
  [[ $# -eq 0 ]] || die "usage: notify-owner.sh"
  local result tmp
  [[ -n "${GH_REPO:-}" && -n "${OWNER:-}" && -n "${RUN_URL:-}" && -n "${NEEDS:-}" ]] \
    || die "GH_REPO, OWNER, RUN_URL, and NEEDS are required"

  result="$(outcome)"
  if [[ "$result" == none ]]; then
    echo "no update; nothing to report"
    return 0
  fi

  tmp="$(mktemp)"
  # shellcheck disable=SC2064 # the path is fixed now
  trap "rm -f -- '${tmp}'" EXIT
  body "$result" > "$tmp"
  if [[ "${DRY_RUN:-}" == true ]]; then
    printf '> dry run: この通知は送信していません。Release も作成していません。\n\n'
  fi
  printf '# %s\n\n' "$(title "$result")"
  cat "$tmp"
  if [[ "${DRY_RUN:-}" == true ]]; then
    return 0
  fi
  gh api --method POST "repos/${GH_REPO}/issues" -f title="$(title "$result")" -F body=@"$tmp" --jq '.html_url' \
    || die "could not open the issue"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
