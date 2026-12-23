#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec java -cp "build/worker.jar:${GSON_JAR:?set GSON_JAR to the absolute path to gson.jar}" aufheben.WorkerKt
