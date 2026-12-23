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

# A fixed pair has no continuation flags to delete. Running the variable
# block pass on this tape added spurious interruptions to F157.
pair='{"seed":0,"budget":32,"program":{"kind":"list","minimum":2,"maximum":2,"lo":0,"hi":5,"fail_at":1}}'
reply=$(printf '%s\n' "$pair" | "$worker")
test "$(printf '%s\n' "$reply" | grep -o '"phase"' | wc -l)" -eq 21
printf '%s\n' "$reply" | grep -Fq '"draws":[[0,1]],"phase":"final","verdict":"fail"'
