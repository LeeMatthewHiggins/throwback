#!/bin/sh
# Run from the project that should receive the skill. Pass --global for all projects.
set -eu
dart pub global activate --source git https://github.com/LeeMatthewHiggins/throwback.git
dart pub global run throwback install-skill "$@"
