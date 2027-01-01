# Project only known fixture values and numeric bounds. No raw messages,
# commands, user-provided strings or arbitrary nested objects.
def count: type == "number" and isfinite and . >= 0 and . == floor;
def number_or_null: if count then . else null end;
def known($values): if IN($values[]) then . else null end;
def valid_pass:
  .status == "passed" and .exhausted == true and
  .checks >= $limit and .violations == 0 and .coverage == ["late-reply"] and
  .missingCoverage == [] and .failures == [];

def confirmation: known(["confirmed","did not reproduce","different failure","inconclusive"]);
def safe_failure:
  select(type == "object" and (.category == "stale-error" or .category == "stale-success"))
  | select(.original | strings | test("^\\.dart_tool/throwback/failure-[a-zA-Z0-9]+/original\\.json\\z"))
  | {category, original, step: (.step | number_or_null),
     confirmation: (.confirmation | confirmation),
     originalConfirmation: (.originalConfirmation | confirmation),
     recommended: (.recommended | known(["original","reduced"]))}
    + if .confirmation == "confirmed" and .reduced == (.original | sub("original.json$";"reduced.json"))
      then {reduced} else {} end;

def valid_control:
  if $mode == "broken" then
    $exit == 1 and .status == "violation" and .violations == 2 and
    .exhausted == true and .missingCoverage == [] and
    (.failures | length) == 2 and
    ([.failures[] | safe_failure | select(.reduced) | .category] | sort) == ["stale-error","stale-success"]
  else
    $exit == 2 and .status == "inconclusive" and .missingCoverage == ["late-reply"] and
    .exhausted == false and .failures == [] and .violations == 0
  end;

def reason:
  if type != "object" then "missing or malformed report"
  elif .scenario != "search.latest-result" or .invariant != "latest-success-remains-visible" or
       .schemaVersion != 1 or .exitCode != $exit or .strict != true then "invalid report header"
  elif .maxCases != $limit or .maxShrinks != 100 or .timeoutMs != 2000 or
       .cases != $limit or (all((.cases, .checks, .violations); count) | not) then "invalid search bounds"
  elif (.failures | type) != "array" then "invalid failure list"
  elif $mode == "broken" or $mode == "incomplete" then
    if valid_control then null else "unexpected control result" end
  elif $exit != 0 or (valid_pass | not) then "unexpected search result"
  else null end;

(try fromjson catch null) | if type == "object" then . else null end
| reason as $reason
| {mode: $mode, valid: ($reason == null), reason: $reason, exitCode: $exit,
   expected: {exitCode: (if $mode == "broken" then 1 elif $mode == "incomplete" then 2 else 0 end),
              cases: $limit, maxCases: $limit, maxShrinks: 100, timeoutMs: 2000},
   status: (.status | known(["passed","violation","inconclusive","sampled"])),
   cases: (.cases | number_or_null), maxCases: (.maxCases | number_or_null),
   checks: (.checks | number_or_null), maxShrinks: (.maxShrinks | number_or_null),
   timeoutMs: (.timeoutMs | number_or_null), violations: (.violations | number_or_null),
   exhausted: (.exhausted | known([true,false])),
   missingCoverage: (.missingCoverage | known([[],["late-reply"]])),
   failures: [.failures | arrays | .[] | safe_failure]}
