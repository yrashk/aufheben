#!/bin/sh
set -eu
cd "$(dirname "$0")"
deps=${JAVA_DEPS:-build/deps}
mkdir -p "$deps" build/main build/test
fetch() {
    jar="$deps/${1##*/}.jar"
    if [ ! -f "$jar" ]; then
        curl -fsSL "https://repo.maven.apache.org/maven2/$1.jar" -o "$jar"
    fi
    echo "$2  $jar" | sha256sum -c -
}
fetch org/eclipse/jdt/ecj/3.40.0/ecj-3.40.0 05cc22a24e7982970f63a405fc6c820bc80b806f27f3c5a6236fc475f8f7152b
fetch com/google/code/gson/gson/2.13.2/gson-2.13.2 dd0ce1b55a3ed2080cb70f9c655850cda86c206862310009dcb5e5c95265a5e0
fetch org/junit/platform/junit-platform-console-standalone/1.11.4/junit-platform-console-standalone-1.11.4 b016ef6b1c3454d6d7c2c88ce081dabf289699686af6622d6e4e2e1b54b4a2fc
junit="$deps/junit-platform-console-standalone-1.11.4.jar"
gson="$deps/gson-2.13.2.jar"
compile() { java -jar "$deps/ecj-3.40.0.jar" -21 -proc:none -warn:-serial "$@"; }
find src/main -name '*.java' > build/main.sources
find src/test -name '*.java' > build/test.sources
compile -d build/main @build/main.sources
compile -cp "build/main:$gson:$junit" -d build/test @build/test.sources
java -jar "$junit" execute --class-path "build/main:build/test:$gson" --scan-class-path --fail-if-no-tests --details summary
java -cp "build/main:build/test:$gson" dev.hegel.Check ../../fixtures
