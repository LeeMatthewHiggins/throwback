#!/usr/bin/env bash
# Run only Throwback's synthetic search fixtures. Never archive a whole cache.
set -euo pipefail

case "${1:-}" in
  smoke) entry=tool/throwback.dart; limit=4 ;;
  nightly) entry=tool/nightly.dart; limit=1920 ;;
  broken) entry=examples/buggy.dart; limit=4 ;;
  incomplete) entry=tool/throwback.dart; limit=2 ;;
  *) echo "Use smoke, nightly, broken or incomplete" >&2; exit 64 ;;
esac

code=0
result=$(dart "$entry" explore search.latest-result --strict --max-cases "$limit" \
  --max-shrinks 100 --timeout-ms 2000 --json) || code=$?

# Use an allowlist so diagnostics and observed application state stay local.
report=$(jq -se --argjson exit "$code" '
  select(length == 1) | .[0] | select(.scenario == "search.latest-result")
  | select(.schemaVersion == 1 and .exitCode == $exit and .strict == true)
  | {schemaVersion, status, exitCode, scenario, invariant, cases, maxCases,
     checks, maxShrinks, timeoutMs, exhausted, missingCoverage, violations,
     failures: [.failures[] | {category, step, confirmation, command, original, failureIdentity}
       + if .confirmation == "confirmed" then {reduced} else {} end]}
' <<<"$result")
echo "$report"
if [[ $code == 0 ]]; then
  jq -e --argjson limit "$limit" '
    .status == "passed" and .exhausted and .cases == $limit and
    .checks >= $limit and .missingCoverage == [] and .violations == 0 and .failures == []
  ' <<<"$report" >/dev/null
  exit 0
fi

evidence=$(mktemp -d "${RUNNER_TEMP:-.dart_tool}/throwback-evidence-XXXXXX")
echo "$report" > "$evidence/result.json"
while IFS= read -r path; do
  [[ "$path" =~ ^\.dart_tool/throwback/failure-[[:alnum:]]+/(original|reduced)\.json$ ]] || exit 64
  target="$evidence/${path#.dart_tool/throwback/}"
  mkdir -p "$(dirname "$target")"
  cp "$path" "$target"
done < <(jq -r '.failures[] | .original, (.reduced // empty)' <<<"$report")
if [[ -n ${GITHUB_OUTPUT:-} ]]; then
  echo "evidence=$evidence" >> "$GITHUB_OUTPUT"
fi
echo "Synthetic replay evidence in $evidence"
exit "$code"
