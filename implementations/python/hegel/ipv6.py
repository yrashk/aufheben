"""IPv6 choices in special.rs network order, see LICENSE.hegel."""
from ipaddress import IPv6Address, IPv6Network

NETWORKS = tuple(map(IPv6Network, (
    "::1/128", "::/128", "::ffff:0:0/96", "64:ff9b::/96", "64:ff9b:1::/48",
    "100::/64", "2001::/23", "2001::/32", "2001:1::1/128", "2001:1::2/128",
    "2001:2::/48", "2001:3::/32", "2001:4:112::/48", "2001:10::/28",
    "2001:20::/28", "2001:db8::/32", "2002::/16", "2620:4f:8000::/48",
    "fc00::/7", "fe80::/10",
)))


def address(tc):
    if tc.raw_integer(0, 1) == 0:
        high = tc.raw_integer(0, 2**64-1)
        low = tc.raw_integer(0, 2**64-1)
        return IPv6Address((high << 64) | low)
    network = NETWORKS[tc.raw_integer(0, len(NETWORKS)-1)]
    return network[tc.raw_integer(0, network.num_addresses-1)]
