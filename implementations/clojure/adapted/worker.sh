#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
exec java -Xmx512m -cp 'adapted/src:src:test:build/deps/*' clojure.main -m aufheben.check "$@"
