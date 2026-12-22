#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec elixir -pa "_build/${MIX_ENV:-dev}/lib/hegel/ebin" ../worker.exs "$@"
