#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec "${PHARO:-pharo}" "${PHARO_IMAGE:-Pharo.image}" st --no-source --quit \
  Aufheben.st ScalarShrink.st ByteGeneration.st FloatGeneration.st \
  ListGeneration.st Collections.st Tree.st ListShrink.st Protocol.st "$@"
