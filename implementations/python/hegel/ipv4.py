"""The ordered special-purpose ranges follow Hegel's special.rs (LICENSE.hegel)."""
from ipaddress import IPv4Address, IPv4Network

NETWORKS = tuple(map(IPv4Network, (
    "0.0.0.0/8", "10.0.0.0/8", "100.64.0.0/10", "127.0.0.0/8",
    "169.254.0.0/16", "172.16.0.0/12", "192.0.0.0/24", "192.0.0.0/29",
    "192.0.0.8/32", "192.0.0.9/32", "192.0.0.10/32", "192.0.0.170/32",
    "192.0.0.171/32", "192.0.2.0/24", "192.31.196.0/24", "192.52.193.0/24",
    "192.88.99.0/24", "192.168.0.0/16", "192.175.48.0/24", "198.18.0.0/15",
    "198.51.100.0/24", "203.0.113.0/24", "240.0.0.0/4", "255.255.255.255/32",
)))


def address(tc, p):
    if "base" in p:
        base = p["base"]
        return IPv4Address(tc.raw_integer(base, base + (1 << (32 - p["prefix"])) - 1))
    if tc.raw_integer(0, 1) == 0:
        return IPv4Address(bytes(tc.raw_integer(0, 255) for _ in range(4)))
    network = NETWORKS[tc.raw_integer(0, len(NETWORKS)-1)]
    return network[tc.raw_integer(0, network.num_addresses-1)]
