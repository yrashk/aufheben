#!/bin/sh
set -eu
# Excluding either zero skips both signs. The smallest positive binary32
# subnormal widens to the binary64 bit pattern 36a0000000000000.
printf '%s\n' '{"seed":1,"budget":1,"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":2.802596928649634e-45,"hi_open":true}}' |
    "$1" | grep -Fq '"draws":[["f64","36a0000000000000"]]'
# Exclude the largest binary32 subnormal. No subnormal remains legal.
printf '%s\n' '{"seed":1,"budget":1,"program":{"kind":"float","width":32,"lo":1.1754942106924411e-38,"lo_open":true,"hi":1.1754943508222875e-38}}' |
    "$1" | grep -Fq '"smallest_nonzero_magnitude":1.1754943508222875e-38'
