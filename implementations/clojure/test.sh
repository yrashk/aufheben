#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build/deps
while read -r digest jar; do
  artifact=${jar%-*}
  version=${jar##*-}
  if [ ! -f "build/deps/$jar" ]; then
    curl -fsSL "https://repo.maven.apache.org/maven2/org/clojure/$artifact/${version%.jar}/$jar" -o "build/deps/$jar.tmp"
    mv "build/deps/$jar.tmp" "build/deps/$jar"
  fi
done <deps.sha256
(cd build/deps && sha256sum -c ../../deps.sha256)
exec ./worker.sh ../../fixtures
