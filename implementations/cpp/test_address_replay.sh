#!/bin/sh
set -eu
worker=$1
# hegeltest 0.6.1 over libhegel 0.53.8, seed 6260705749513799526.
# The second tape in each pair lacks the final required field.
check_address() {
    request='{"op":"replay","program":%s,"blob":"%s"}'
    printf "$request\n" "$1" "$2" | "$worker" |
        grep -Fq "\"draws\":[\"$3\"],\"phase\":\"final\",\"verdict\":\"fail\""
    printf "$request\n" "$1" "$4" | "$worker" | grep -Fq '"error":'
}
check_address '{"kind":"ipv4"}' AXicY2UAAi5GBjhlBKHiGbiYgNQ3qKglABi9Af4= \
    50.95.246.57 AAQAAAAACgEAAAAAAAoBAAAAMgAKAQAAAF8ACgIAAAD2AA==
check_address '{"kind":"ipv4","base":3221225984,"prefix":24}' AAEAAAAACgUAAAAhAgDAAA== \
    192.0.2.33 AAAAAAA=
check_address '{"kind":"ipv6","mixed":false}' AXicY2YAAi5GBjDFBCQ+M0Hox1IADdECGQ== \
    00000000000002f30000000000001ae3 AAIAAAAACgEAAAAAAAoCAAAA8wI=
check_address '{"kind":"uuid","version":4,"allow_nil":false}' AAIAAAAACgIAAABnAQAKAgAAAPMC \
    000000000000416780000000000002f3 AAEAAAAACgIAAABnAQ==
