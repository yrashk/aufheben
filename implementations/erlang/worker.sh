#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec erl +S 2 -noshell -pa ebin -eval 'aufheben_check:main(),halt().'
