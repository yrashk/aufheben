#!/bin/sh
set -eu
exec "$(dirname "$0")/run.sh" Tests.st CallbackTests.st ScalarTests.st ListTests.st \
    ListShrinkTests.st ByteTests.st CharacterTests.st FloatTests.st CollectionTests.st CountedTests.st StreamTests.st SiblingTests.st ClonePairTests.st Verify.st
