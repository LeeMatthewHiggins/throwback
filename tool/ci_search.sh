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

# Raw stdout never goes into a log or artifact, even for malformed JSON.
sources=$(jq -Rs --arg mode "$1" --argjson exit "$code" --argjson limit "$limit" \
  -f tool/search_report.jq <<<"$result")
# Preserve private source paths only for local lookup. Use stable indices
# in all staged files and logs, including when a header is malformed.
report=$(jq '
  .failures |= (to_entries | map(
    ".dart_tool/throwback/failure-\(.key)" as $dir
    | .value | .original = "\($dir)/original.json"
    | if .reduced then .reduced = "\($dir)/reduced.json" else . end
  ))
' <<<"$sources")
echo "$report"
if jq -e '.valid and .exitCode == 0' <<<"$report" >/dev/null; then
  exit 0
fi

evidence=$(mktemp -d "${RUNNER_TEMP:-.dart_tool}/throwback-evidence-XXXXXX")
echo "$report" > "$evidence/result.json"
if [[ -n ${GITHUB_OUTPUT:-} ]]; then
  echo "evidence=$evidence" >> "$GITHUB_OUTPUT"
fi
echo "Synthetic replay evidence in $evidence"

# Only validated paths for these synthetic searches can reach the artifact.
while read -r index path; do
  [[ "$path" =~ ^\.dart_tool/throwback/failure-[[:alnum:]]+/(original|reduced)\.json$ ]] || exit 64
  target="$evidence/failure-$index/${path##*/}"
  mkdir -p "$(dirname "$target")"
  if [[ ! -f "$path" || -L "$path" || -L "${path%/*}" ]] ||
      ! jq -se -f tool/synthetic_trace.jq "$path" > "$target" 2>/dev/null; then
    jq '.valid = false | .reason = "missing or invalid synthetic trace"' \
      <<<"$report" > "$evidence/result.json"
    exit 64
  fi
done < <(jq -r '
  .failures | to_entries[] | .key as $index | .value
  | (.original, (.reduced // empty)) | "\($index) \(.)"
' <<<"$sources")
# A malformed control must never mimic an expected exit of 1 or 2.
jq -e '.valid' <<<"$report" >/dev/null || exit 64
exit "$code"
