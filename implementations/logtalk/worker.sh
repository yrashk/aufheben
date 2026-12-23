#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec swipl -q -f none -s "$LOGTALKHOME/integration/logtalk_swi.pl" -s loader.pl -g main -t halt
