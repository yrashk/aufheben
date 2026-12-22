#!/bin/sh
# Run selected, unedited test forms in a namespace without the unrelated imports.
set -eu
cd "$(dirname "$0")"
rev=6da98b8c715140eab3d84114f5d5fed25f62abc5
mkdir -p build
file=build/generator_test.clj
if [ ! -f "$file" ]; then
  curl -fsSL "https://raw.githubusercontent.com/aphyr/hegel-clj/$rev/test/hegel_clj/generator_test.clj" -o "$file"
fi
echo "60d088de78cb9d1a4e118eed093d863b8f78bba6ba67b69959838c6b12528646  $file" | sha256sum -c -
cat >build/selected.clj <<'CLJ'
(ns selected
  (:require [clojure.test :refer [deftest is run-tests]]
            [hegel-clj.core :as h]
            [hegel-clj.generator :as g]
            [hegel-clj.clojure-test :refer [with]]))
CLJ
sed -n '46,49p;62,67p;77,98p' "$file" >>build/selected.clj
cat >>build/selected.clj <<'CLJ'
(let [{:keys [test fail error]} (run-tests 'selected)]
  (assert (and (= test 5) (zero? (+ fail error)))))
CLJ
paths=src
if [ "${1:-}" = adapted ]; then paths=adapted/src:src; fi
exec java -Xmx512m -cp "$paths:build/deps/*" clojure.main build/selected.clj
