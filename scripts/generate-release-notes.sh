#!/usr/bin/env bash
# Write the body of an automated release (Markdown, Japanese) to stdout.
#
# Usage: generate-release-notes.sh <kind> <trigger> <version> <source tag> <changes.tsv> <checksum file>
#   kind           release | draft
#   trigger        monthly | weekly | manual
#   changes.tsv    output of scripts/compare-sbom.sh
#   checksum file  the .sha256 file of the archive
# Environment:
#   VULNERABILITIES  optional: output of scripts/decide-vulnerability-response.sh, to list what the
#                    release fixes
#   RUN_URL          optional: link to the workflow run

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

# format_vulnerabilities <decision.json> <targets|pending>: Markdown table; nothing when the list is
# empty. The values come from outside the repository, so anything unexpected is an error.
format_vulnerabilities() {
  jq -r --arg list "$2" '
    def link: if startswith("CVE-") then "[\(.)](https://ubuntu.com/security/\(.))"
      elif startswith("USN-") then "[\(.)](https://ubuntu.com/security/notices/\(.))"
      elif startswith("GHSA-") then "[\(.)](https://github.com/advisories/\(.))"
      else "[\(.)](https://pkg.go.dev/vuln/\(.))" end;
    def cve_link: if .kind == "docker" and (.id | startswith("CVE-")) then "[\(.id)](https://www.cve.org/CVERecord?id=\(.id))" else (.id | link) end;
    def severity: [(if .cvss then "CVSS \(.cvss)" else empty end),
      (if .priority then (if .kind == "ubuntu" then "Ubuntu" else "GitHub" end) + ": \(.priority)" else empty end)] | join("、");
    .[$list]
    | map(if ([.id, .usns[]] | all(test("^(CVE-[0-9]{4}-[0-9]{4,}|USN-[0-9]+-[0-9]+|GHSA(-[a-z0-9]{4}){3}|GO-[0-9]{4}-[0-9]+)$")))
          and ([.package, .installed, .fixed // "-", .priority // "-"] | all(test("^[A-Za-z0-9.+:~-]+$")))
          and (.cvss | type | IN("number", "null"))
          and ((.reason // "no-fix") | IN("no-fix", "new-major"))
        then . else error("unexpected value in the list of vulnerabilities") end)
    | if length == 0 then empty
      else "| 脆弱性 | USN | 深刻度 | パッケージ | 影響する版 | 修正された版 |\n|---|---|---|---|---|---|",
        (.[] | "| \(cve_link) | \(.usns | map(link) | join("、") | if . == "" then "—" else . end) | \(severity) | `\(.package)` | \(.installed) | "
          + (if .fixed == null then "なし" elif .reason == "new-major" then "\(.fixed)（`docker-ce` の新しいメジャー）" else .fixed end) + " |")
      end' "$1"
}

main() {
  [[ $# -eq 6 ]] || die "usage: generate-release-notes.sh <kind> <trigger> <version> <source tag> <changes.tsv> <checksum file>"
  local kind="$1" trigger="$2" version="$3" source_tag="$4" changes="$5" checksum="$6"
  local label sha256 vulnerabilities=""
  [[ -f "$changes" ]] || die "missing ${changes}"
  [[ -f "$checksum" ]] || die "missing ${checksum}"
  case "$trigger" in
    monthly) label="月次のパッケージ更新" ;;
    weekly) label="週次の脆弱性チェックによる緊急の更新" ;;
    manual) label="人による自動リリースの手動起動" ;;
    *) die "unknown trigger: ${trigger}" ;;
  esac
  sha256="$(cut -d' ' -f1 "$checksum")"
  if [[ -n "${VULNERABILITIES:-}" ]]; then
    vulnerabilities="$(format_vulnerabilities "$VULNERABILITIES" targets)"
    [[ -n "$vulnerabilities" ]] || die "no vulnerability in ${VULNERABILITIES}"
  fi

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
  if [[ -n "$vulnerabilities" ]]; then
    printf '\n## 対象の脆弱性\n\n%s\n' "$vulnerabilities"
  fi
  printf '\n## 更新されたパッケージ（%s → %s）\n\n' "$source_tag" "$version"
  format_changes "$changes"
  printf '\n## 成果物\n\n`tar.gz` の SHA-256: `%s`\n' "$sha256"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
