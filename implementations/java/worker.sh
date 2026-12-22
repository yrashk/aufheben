#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec java -cp "build/main:build/test:${JAVA_DEPS:-build/deps}/gson-2.13.2.jar" dev.hegel.Check
