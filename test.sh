#!/bin/zsh
# Runs the tests on this Mac. Needs Xcode. Uses a temporary settings folder, never your own buttons.
set -e; cd "$(dirname "$0")"
swift test --scratch-path build/tests "$@"
