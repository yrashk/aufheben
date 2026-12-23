#!/bin/sh
set -eu
case "$0" in */*) cd "${0%/*}" ;; esac
cd ../..
for corpus in fixtures/*.json; do
    racket implementations/racket/verify.rkt "$corpus"
    racket implementations/racket/compare.rkt "$corpus"
done
for corpus in fixtures/oracle/*.json properties/fixtures/clone-*.json; do
    racket implementations/racket/compare.rkt "$corpus"
done
racket implementations/racket/callback-test.rkt
racket implementations/racket/properties.rkt
racket implementations/racket/worker-test.rkt
