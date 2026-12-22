#!/bin/sh
set -eu
cd "$(dirname "$0")"
ruby --disable-gems verify.rb
ruby test/native_test.rb
for api in meganemura hiasinho; do
  (cd "$api"; for file in test/*_test.rb; do ruby -Ilib "$file"; done)
done
