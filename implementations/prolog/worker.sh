#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec swipl -q -f none -s protocol.pl -g 'protocol:serve(answer)' -t halt
