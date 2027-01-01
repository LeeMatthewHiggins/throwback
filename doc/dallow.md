# Reproduce the Dallow parser bug

Dallow stores accepted findings in a JSON baseline. Its parser should
reject malformed fields with `GateException`. Before [Dallow #112](https://github.com/LeeMatthewHiggins/dallow/pull/112),
an integer in `kind` caused a Dart `TypeError` instead.

## Run both revisions

From a Throwback checkout with Dart 3.11 or later and Git, run these
commands in a POSIX shell. The last command takes three local directories
in order, one for Throwback and two for Dallow. Only use trusted checkouts.

```sh
dart pub get
work=$(mktemp -d)
git clone https://github.com/LeeMatthewHiggins/dallow.git "$work/dallow"
git -C "$work/dallow" worktree add --detach "$work/before" db67d37a59f9ea539ad6424118040def0aa1dba8
git -C "$work/dallow" worktree add --detach "$work/after" 5b79cebbe9f3e6bbb44e77dc2808dc13c73ea8c0
dart tool/dallow_case.dart . "$work/before" "$work/after"
```

The [runner](../tool/dallow_case.dart) creates and removes a temporary Dart
package per revision. Dallow stays out of Throwback's dependencies. Append
`--offline` to the last command if the dependencies are already cached.
The Git checkouts stay in `$work` for inspection.

| Dallow | Cases | Expected rejections | Violations | Saved trace |
| --- | ---: | ---: | ---: | --- |
| [Before](https://github.com/LeeMatthewHiggins/dallow/tree/db67d37a59f9ea539ad6424118040def0aa1dba8) | 30 | 5 | 25 | Violation |
| [After](https://github.com/LeeMatthewHiggins/dallow/tree/5b79cebbe9f3e6bbb44e77dc2808dc13c73ea8c0) | 30 | 30 | 0 | Pass |

The command succeeds when it reproduces the old failures and verifies the
fix. A mismatch or incomplete run exits nonzero.

## What the scenario checks

The [scenario](../examples/dallow_baseline.dart) replaces one field at a time
in a synthetic baseline. It tries `7`, `2.4`, `true`, `[]` and `{}` in
`fingerprint`, `kind`, `package`, `file`, `symbol` and `message`. The old
parser validated `fingerprint` and cast the other five fields to strings.

Each case starts and ends with a valid document. Exploration stops the failing
case at the mutation. Shrinking removes the first control and leaves only [the action that sets
`kind` to `7`](../examples/dallow-baseline.json). The runner compares that
reduction with the checked-in trace and replays the same trace against
both revisions. Running all 30 cases also checks the other affected fields.

The adapter treats a `TypeError` or accidental acceptance of a malformed
field as a violation. An unexpected exception escapes the adapter and
makes the run inconclusive. The [unit tests](../test/dallow_baseline_test.dart)
exercise this distinction without loading Dallow.
