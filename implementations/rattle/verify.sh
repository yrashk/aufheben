#!/bin/sh
# Supply an absolute worker path when invoking outside this directory.
set -eu
fixtures=$(dirname "$0")/../../fixtures
for file in "$fixtures"/*.json "$fixtures"/oracle/*.json; do
    printf '%s ' "$(basename "$file")"
    "$1" --verify < "$file"
done
