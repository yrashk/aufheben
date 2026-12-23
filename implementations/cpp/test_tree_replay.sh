#!/bin/sh
set -eu
worker=$1
request='{"op":"replay","program":{"kind":"tree","depth":0,"leaves":1,"lo":1,"hi":3},"blob":"%s"}'
# After two completed retries the third stop is forced. An absent marker
# and a stale integer must both produce the same canonical consumed tape.
short=$(printf "$request\n" 'AAgAAAABAAAKAQAAAAEBAQEAAAoBAAAAAgEBAQAACgEAAAAD' | "$worker")
stale=$(printf "$request\n" 'AAkAAAABAAAKAQAAAAEBAQEAAAoBAAAAAgEBAQAACgEAAAADAAoBAAAAAQ==' | "$worker")
test "$short" = "$stale"
printf '%s\n' "$short" | grep -Fq '"draws":[3],"phase":"final","verdict":"fail"'
# The first stop is ordinary and cannot be synthesized.
printf "$request\n" 'AAIAAAABAAAKAQAAAAE=' | "$worker" | grep -Fq '"error":'
