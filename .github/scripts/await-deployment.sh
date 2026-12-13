#!/usr/bin/env bash
set -euo pipefail

readonly revision="$1"
readonly repository="$GITHUB_REPOSITORY"
readonly status_branch="prod-status"
readonly attempts="${DEPLOY_POLL_ATTEMPTS:-120}"
readonly pause_seconds="${DEPLOY_POLL_SECONDS:-10}"
readonly summary_file="${GITHUB_STEP_SUMMARY:-/dev/null}"

latest_report() {
  gh api "repos/$repository/contents/status.env?ref=$status_branch" \
    --header "Accept: application/vnd.github.raw" 2>/dev/null || true
}

field() {
  sed -n "s/^$1=//p" <<< "$report" | head -n 1
}

report_covers_revision() {
  local deployed relation
  deployed="$(field revision)"
  [[ -n "$deployed" ]] || return 1
  relation="$(gh api "repos/$repository/compare/$revision...$deployed" --jq .status 2>/dev/null || true)"
  [[ "$relation" == identical || "$relation" == ahead ]]
}

summarise_report() {
  echo "$report"
  {
    echo "### PROD deploy of \`${revision:0:7}\`: $(field result)"
    echo
    echo "| Service | State |"
    echo "| --- | --- |"
    for service in $(field services); do
      echo "| ${service%%=*} | ${service#*=} |"
    done
  } >> "$summary_file"
}

for ((attempt = 1; attempt <= attempts; attempt++)); do
  report="$(latest_report)"
  if report_covers_revision; then
    summarise_report
    [[ "$(field result)" == success ]]
    exit
  fi
  sleep "$pause_seconds"
done

echo "::error::The host did not report a result for ${revision:0:7} in time."
exit 1
