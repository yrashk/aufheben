#!/bin/sh
set -eu
cd "$(dirname "$0")"
rev=82706da487e508097b87bebd283b0daf02149ecb
dir=_build/original
mkdir -p "$dir" "$dir/selected"
fetch() {
  file="$dir/$1.exs"
  if [ ! -f "$file" ]; then
    curl -fsSL "https://raw.githubusercontent.com/mvkvc/hegel-elixir/$rev/test/$1.exs" -o "$file"
  fi
  echo "$2  $file" | sha256sum -c -
}
fetch generators_test de6bdbb21e5cc1717ad879ba1ec9800f9565cc0b8e6a78874ce6f408a381a3bc
fetch hegel_test d4ec2bc7900cd198a6ca949e4661eb3ac1da62ed55e504946229567592f125d0
fetch runner_failure_test efaac8b92fb29cb42e76b58a431c78da361861583150d9d9d531f5b745688195
# Keep the original test bodies, helpers and filenames for origin assertions.
{ sed -n '1,30p;509,564p' "$dir/generators_test.exs"; echo end; } >"$dir/selected/generators_test.exs"
sed -n '1,7p;17,54p;76,92p;109,154p' "$dir/hegel_test.exs" >"$dir/selected/hegel_test.exs"
{
  sed -n '1,92p;104,150p' "$dir/runner_failure_test.exs"
  echo '  end'
  sed -n '202,210p' "$dir/runner_failure_test.exs"
} >"$dir/selected/runner_failure_test.exs"
mix compile --warnings-as-errors
exec elixir -pa "_build/${MIX_ENV:-dev}/lib/hegel/ebin" -e 'ExUnit.start(); Enum.each(System.argv(), &Code.require_file/1)' "$dir"/selected/*.exs
