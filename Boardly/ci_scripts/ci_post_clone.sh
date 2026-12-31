#!/bin/sh
# Xcode Cloud runs this right after cloning, before every action, and fails the build if
# it fails. It covers what the Boardly scheme can't test: BoardlyKit's own SwiftPM tests,
# and the localization guard. Pull requests only, so it never slows a TestFlight build.
set -eu

if [ -z "${CI_PULL_REQUEST_NUMBER:-}" ]; then
    echo "Not a pull request: skipping the BoardlyKit tests and the localization guard."
    exit 0
fi

cd "$CI_PRIMARY_REPOSITORY_PATH"
python3 Scripts/check-localization.py
swift test
