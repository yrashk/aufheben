#!/bin/sh
set -eu
cd "$(dirname "$0")"
sbcl --script tests.lisp
sbcl --script prefix-tests.lisp
sbcl --script verify.lisp
