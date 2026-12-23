#!/usr/bin/env bash
# Run the Spindle test suite.
set -euo pipefail
cd "$(dirname "$0")/.."
swift test "$@"
