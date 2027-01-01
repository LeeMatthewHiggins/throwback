#!/bin/sh
# Run from the project that should receive the skill. Pass --global for all projects.
set -eu
dart pub global activate throwback
dart pub global run throwback install-skill "$@"
