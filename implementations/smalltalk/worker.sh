#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec "${PHARO:-pharo}" "${PHARO_IMAGE:-Pharo.image}" st --no-source --quit Aufheben.st Protocol.st Serve.st
