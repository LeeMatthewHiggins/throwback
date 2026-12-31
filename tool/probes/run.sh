#!/usr/bin/env bash
# Materialize standalone test packages outside Throwback's dependency graph.
set -euo pipefail

source_dir=$(cd "$(dirname "$0")" && pwd)
mode=${1:-all}
case "$mode" in
  all|temporal|flutter|hegel) ;;
  *) echo "Use all, temporal, flutter or hegel" >&2; exit 64 ;;
esac
if [[ -n ${2:-} && $2 != --offline ]]; then
  echo "The only optional argument is --offline" >&2
  exit 64
fi

workspace=$(mktemp -d "${TMPDIR:-/tmp}/throwback-probes.XXXXXXXX")
echo "Probe packages and witnesses: $workspace"

prepare() {
  mkdir "$workspace/$1"
  cd "$workspace/$1"
  cat > pubspec.yaml <<YAML
name: throwback_${1}_probe
publish_to: none
environment:
  sdk: ^3.11.0
dependencies:
YAML
  if [[ $1 != hegel ]]; then
    cp "$source_dir/search.dart.txt" search.dart
    cat >> pubspec.yaml <<'YAML'
  temporal_prop: 0.1.4
  temporal_prop_core: 0.1.2
YAML
  fi
}

if [[ $mode == all || $mode == temporal ]]; then
  prepare temporal
  cp "$source_dir/temporal.dart.txt" temporal.dart
  dart pub get ${2:+"$2"}
  dart analyze --fatal-infos
  dart run temporal.dart
  dart run temporal.dart replay
fi

if [[ $mode == all || $mode == flutter ]]; then
  prepare flutter
  mkdir test
  cp "$source_dir/widget_test.dart.txt" test/widget_test.dart
  cat >> pubspec.yaml <<'YAML'
  flutter:
    sdk: flutter
  temporal_prop_flutter: 0.1.3
dev_dependencies:
  flutter_test:
    sdk: flutter
YAML
  flutter pub get ${2:+"$2"}
  flutter analyze --no-pub --fatal-infos
  flutter test --no-pub -r expanded
  flutter test --no-pub -r expanded --dart-define=REPLAY=true
fi

if [[ $mode == all || $mode == hegel ]]; then
  prepare hegel
  cp "$source_dir/hegel.dart.txt" hegel.dart
  echo '  hegeltest: 0.12.0' >> pubspec.yaml
  dart pub get ${2:+"$2"}
  dart analyze --fatal-infos
  dart run hegel.dart
  dart run hegel.dart replay
  dart run hegel.dart fixed
fi
