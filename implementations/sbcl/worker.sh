#!/bin/sh
set -eu
exec sbcl --script "$(dirname "$0")/worker.lisp" "$@"
