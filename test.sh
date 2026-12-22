#!/bin/sh
set -eu
case "$0" in */*) cd "${0%/*}" ;; esac
for corpus in fixtures/*.json; do
    racket implementations/racket/verify.rkt "$corpus"
    racket implementations/racket/compare.rkt "$corpus"
done
racket implementations/racket/compare.rkt fixtures/oracle/values.json
racket implementations/racket/compare.rkt fixtures/oracle/floats.json
racket implementations/racket/compare.rkt fixtures/oracle/budgets.json
racket implementations/racket/properties.rkt
