#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p ebin
erlc -Werror -I include -o ebin src/*.erl test/*.erl
erl +S 2 -noshell -pa ebin -eval '
  ok = eunit:test([hegel_tests,scalar_tests],[verbose]),
  aufheben_check:verify("../../fixtures"),
  halt().'
