#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
./test.sh
./adapted/worker.sh ../../fixtures
./upstream.sh adapted
java -Xmx512m -cp 'adapted/src:src:build/deps/*' clojure.main adapted/check.clj
