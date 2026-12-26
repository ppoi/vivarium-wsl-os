#!/usr/bin/env bash
# Write the body of an automated release (Markdown, Japanese) to stdout.
#
# Usage: generate-release-notes.sh <kind> <trigger> <version> <source tag> <changes.tsv> <checksum file>
#   kind           release | draft
#   trigger        monthly | weekly | manual
#   changes.tsv    output of scripts/compare-sbom.sh
#   checksum file  the .sha256 file of the archive
# Environment:
#   ADVISORIES     optional: CVE and USN identifiers, separated by spaces or newlines. Anything
#                  else is an error, because the identifiers come from outside the repository.
#   RUN_URL        optional: link to the workflow run

# The backticks in the single-quoted formats are Markdown, not command substitutions.
# shellcheck disable=SC2016

set -Eeuo pipefail

die() {
  printf 'generate-release-notes: error: %s\n' "$*" >&2
  exit 1
}

# format_changes <changes.tsv>: Markdown table of the changed packages.
format_changes() {
  if [[ ! -s "$1" ]]; then
    printf 'パッケージの変更はありません。\n'
    return 0
  fi
  printf '| パッケージ | 旧 | 新 |\n|---|---|---|\n'
  awk -F'\t' '{ printf "| `%s` | %s | %s |\n", $1, ($2 == "-" ? "（追加）" : $2), ($3 == "-" ? "（削除）" : $3) }' "$1"
}

# format_advisories <identifiers>: Markdown list of links.
format_advisories() {
  local id
  local -a ids
  read -r -d '' -a ids <<<"$1" || true
  for id in "${ids[@]}"; do
    if [[ "$id" =~ ^CVE-[0-9]{4}-[0-9]{4,}$ ]]; then
      printf -- '- [%s](https://ubuntu.com/security/%s)\n' "$id" "$id"
    elif [[ "$id" =~ ^USN-[0-9]+-[0-9]+$ ]]; then
      printf -- '- [%s](https://ubuntu.com/security/notices/%s)\n' "$id" "$id"
    else
      die "not a CVE or USN identifier: ${id}"
    fi
  done
}

main() {
  [[ $# -eq 6 ]] || die "usage: generate-release-notes.sh <kind> <trigger> <version> <source tag> <changes.tsv> <checksum file>"
  local kind="$1" trigger="$2" version="$3" source_tag="$4" changes="$5" checksum="$6"
  local label advisories sha256
  [[ -f "$changes" ]] || die "missing ${changes}"
  [[ -f "$checksum" ]] || die "missing ${checksum}"
  case "$trigger" in
    monthly) label="月次のパッケージ更新" ;;
    weekly) label="週次の脆弱性チェックによる緊急の更新" ;;
    manual) label="人による自動リリースの手動起動" ;;
    *) die "unknown trigger: ${trigger}" ;;
  esac
  sha256="$(cut -d' ' -f1 "$checksum")"
  advisories="$(format_advisories "${ADVISORIES:-}")"

  printf '## 概要\n\n'
  printf '%s のパッケージを更新した版です。機能と設定は %s から変わりません。\n\n' "$source_tag" "$source_tag"
  printf -- '- 契機: %s\n' "$label"
  case "$kind" in
    release)
      printf -- '- **実機受入は未実施です。** 自動検証に合格したため、自動で公開しました。\n'
      ;;
    draft)
      printf -- '- **実機受入は未実施です。** 公開の前に、`docs/release.md` の受入チェックリストを実施してください。\n'
      ;;
    *) die "unknown kind: ${kind}" ;;
  esac
  if [[ -n "${RUN_URL:-}" ]]; then
    printf -- '- 実行ログ: %s\n' "$RUN_URL"
  fi
  if [[ -n "$advisories" ]]; then
    printf '\n## 対象の脆弱性\n\n%s\n' "$advisories"
  fi
  printf '\n## 更新されたパッケージ（%s → %s）\n\n' "$source_tag" "$version"
  format_changes "$changes"
  printf '\n## 成果物\n\n`tar.gz` の SHA-256: `%s`\n' "$sha256"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
