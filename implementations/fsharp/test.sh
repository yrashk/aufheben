#!/bin/sh
set -eu
cd "$(dirname "$0")"
dotnet build Check -c Release
worker=Check/bin/Release/net8.0/Check.dll
dotnet "$worker" test
dotnet "$worker" verify ../../fixtures
