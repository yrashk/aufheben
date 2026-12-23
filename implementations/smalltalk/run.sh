#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec "${PHARO:-pharo}" "${PHARO_IMAGE:-Pharo.image}" st --no-source --quit \
  Aufheben.st ScalarShrink.st ByteGeneration.st FloatGeneration.st \
  ListGeneration.st Collections.st Characters.st Tree.st ListShrink.st Counted.st Streams.st Siblings.st ClonePairs.st Protocol.st "$@"
