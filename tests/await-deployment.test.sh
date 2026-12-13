#!/usr/bin/env bash
set -euo pipefail

repository_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

export PATH="$work_dir/bin:$PATH"
export FAKE_REPORT="$work_dir/status.env"
export GITHUB_REPOSITORY="wortlauts/wortlaut-infra"
export GITHUB_STEP_SUMMARY="$work_dir/summary.md"
export DEPLOY_POLL_ATTEMPTS=2
export DEPLOY_POLL_SECONDS=0
mkdir -p "$work_dir/bin"

cat > "$work_dir/bin/gh" <<'FAKE'
#!/usr/bin/env bash
case "$2" in
  */contents/status.env*) cat "$FAKE_REPORT" ;;
  */compare/wanted...wanted) echo identical ;;
  */compare/wanted...newer) echo ahead ;;
  */compare/wanted...older) echo behind ;;
  *) exit 1 ;;
esac
FAKE
chmod +x "$work_dir/bin/gh"

failures=0

check() {
  local description="$1"
  shift
  if "$@"; then
    echo "ok     $description"
  else
    echo "FAILED $description"
    failures=$((failures + 1))
  fi
}

host_reports() {
  printf 'revision=%s\nresult=%s\nservices=%s\n' "$1" "$2" "api=running/healthy frontend=running/healthy" > "$FAKE_REPORT"
}

confirmation_succeeds() {
  "$repository_dir/.github/scripts/await-deployment.sh" wanted > "$work_dir/output.log" 2>&1
}

not() { ! "$@"; }

rm -f "$FAKE_REPORT"
check "a host that never reported is not confirmed" not confirmation_succeeds
check "a missing report is named as the reason" grep -q "did not report a result" "$work_dir/output.log"

host_reports older success
check "a report about an older revision is not enough" not confirmation_succeeds

host_reports wanted success
check "a successful deployment of the revision is confirmed" confirmation_succeeds
check "the state of the services is summarised" grep -qx "| api | running/healthy |" "$GITHUB_STEP_SUMMARY"

host_reports newer success
check "a successful deployment of a later revision is confirmed" confirmation_succeeds

host_reports wanted failure
check "a failed deployment is not confirmed" not confirmation_succeeds

if [[ "$failures" -gt 0 ]]; then
  echo "$failures check(s) failed."
  exit 1
fi
