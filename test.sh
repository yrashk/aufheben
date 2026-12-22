#!/bin/sh
# Keep the caller's directory so relative worker paths resolve as written.
set -eu
if [ "$#" -eq 0 ]; then
    echo 'Usage: sh test.sh COMMAND [ARG ...]  (see README.md for worker commands)' >&2
    exit 2
fi
exec python3 -S "$(dirname "$0")/properties/conformance.py" --worker "$@"
