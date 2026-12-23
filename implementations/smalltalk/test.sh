#!/bin/sh
set -eu
exec "$(dirname "$0")/run.sh" Tests.st ScalarTests.st ListTests.st \
    ListShrinkTests.st ByteTests.st CharacterTests.st FloatTests.st CollectionTests.st Verify.st
