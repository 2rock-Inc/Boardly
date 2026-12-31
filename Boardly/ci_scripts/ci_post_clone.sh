#!/bin/sh
# Xcode Cloud runs this right after cloning, before every action, and fails the build if
# it fails. It covers what the Boardly scheme can't test: BoardlyKit's own SwiftPM tests,
# and the localization guard. Only for a pull request's test action, so it never slows
# a TestFlight build and runs once when the workflow also archives.
set -eu

if [ -z "${CI_PULL_REQUEST_NUMBER:-}" ] || [ "${CI_XCODEBUILD_ACTION:-}" != "build-for-testing" ]; then
    echo "Not a pull request's test action: skipping the BoardlyKit tests and the localization guard."
    exit 0
fi

cd "$CI_PRIMARY_REPOSITORY_PATH"
python3 Scripts/check-localization.py
swift test
