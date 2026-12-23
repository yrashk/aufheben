#!/bin/sh
set -eu
# F164. The raised threshold passes, with only the seven consumed nodes.
worker=$1
request='{"op":"replay","program":{"kind":"list","minimum":3,"maximum":5,"lo":0,"hi":3,"fail_at":10},"blob":"%s"}'
reply=$(printf "$request\n" 'AAgAAAABAQAKAQAAAAMBAQAKAQAAAAMBAQAKAQAAAAMBAAEB' | "$worker")
printf '%s\n' "$reply" | grep -Fq '"draws":[[3,3,3]],"phase":"final","verdict":"pass"'
printf '%s\n' "$reply" | grep -Fq '"blob":"AXicY2dgYGBkZOBiBNLMWBgMAAQZADk="'
# The same values without the stop marker must fail decoding during replay.
printf "$request\n" 'AAYAAAABAQAKAQAAAAMBAQAKAQAAAAMBAQAKAQAAAAM=' | "$worker" | grep -Fq '"error":'
