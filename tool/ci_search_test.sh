#!/usr/bin/env bash
# Feed the real gate a zero-exit report, changing one field at a time.
set -euo pipefail

unset GITHUB_OUTPUT
RUNNER_TEMP=$(mktemp -d)
export RUNNER_TEMP
trap 'rm -rf "$RUNNER_TEMP"' EXIT

dart() { printf '%s\n' "$probe"; }
export -f dart
export probe

for mode in smoke nightly; do
  baseline=$(jq -c --arg mode "$mode" '
    .timeoutMs = 2000 |
    if $mode == "nightly" then
      .entryPoint = "tool/nightly.dart" | .cases = 1920 | .maxCases = 1920 | .checks = 5760
    else . end
  ' doc/results/passed.json)
  probe=$baseline
  bash tool/ci_search.sh "$mode" >/dev/null

  for change in \
    '.exhausted = "false"' '.exhausted = false' 'del(.exhausted)' \
    '.checks = "0"' '.checks += 0.5' '.checks = -1' '.checks = 0' 'del(.checks)' \
    '.cases -= 1' '.cases |= tostring' '.maxCases += 1' \
    '.violations = "0"' '.violations = 1' '.failures = {}' \
    '.coverage = []' '.missingCoverage = ["late-reply"]' \
    '.strict = "true"' '.status = "sampled"' '.exitCode = 1' \
    '.invariant = null' '.timeoutMs = "2000"' 'del(.maxShrinks)'
  do
    probe=$(jq -c "$change" <<<"$baseline")
    if bash tool/ci_search.sh "$mode" >/dev/null; then
      echo "$mode accepted invalid report with $change" >&2
      exit 1
    fi
  done
done

GITHUB_OUTPUT="$RUNNER_TEMP/outputs"
export GITHUB_OUTPUT
verify_diagnostic() {
  : > "$GITHUB_OUTPUT"
  local code=0 dir
  bash tool/ci_search.sh "$1" > "$RUNNER_TEMP/log" || code=$?
  test "$code" = 64
  dir=$(sed -n 's/^evidence=//p' "$GITHUB_OUTPUT")
  jq -e --arg reason "$2" '
    .valid == false and .reason == $reason and .expected.cases == 4
  ' "$dir/result.json" >/dev/null
  if grep -R -q 'PRIVATE' "$dir" "$RUNNER_TEMP/log"; then exit 1; fi
}

probe='{"failures":[{"category":"stale-success","original":".dart_tool/throwback/failure-PRIVATEINPUT/original.json"}]}'
verify_diagnostic smoke 'missing or invalid synthetic trace'
probe=''
verify_diagnostic smoke 'missing or malformed report'
probe='PRIVATE_INPUT{'
verify_diagnostic smoke 'missing or malformed report'
probe=$(jq -c '.timeoutMs = 2000 | .cases = 3 | .message = "PRIVATE_INPUT"' doc/results/passed.json)
verify_diagnostic smoke 'invalid search bounds'
jq -e '.cases == 3' "$(sed -n 's/^evidence=//p' "$GITHUB_OUTPUT")/result.json" >/dev/null
probe=$(jq -c '.cases = 4' <<<"$probe")
verify_diagnostic broken 'unexpected control result'
: > "$GITHUB_OUTPUT"
bash tool/ci_search.sh smoke >/dev/null
test ! -s "$GITHUB_OUTPUT"

# Even files in an allowed location must match the synthetic vocabulary.
jq -se -f tool/synthetic_trace.jq examples/stale-search.json >/dev/null
if jq '.steps[0].query = "PRIVATE_INPUT"' examples/stale-search.json |
    jq -se -f tool/synthetic_trace.jq >/dev/null; then
  exit 1
fi
