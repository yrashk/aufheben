//! Network order follows libhegel special.rs (MIT, see LICENSE.hegel).
//! Each entry stores the network address and the number of host bits.
use super::{IBig, TestCase};
use std::net::{Ipv4Addr, Ipv6Addr};

const V4: &[(u32, u8)] = &[
    (0x00000000, 24),
    (0x0a000000, 24),
    (0x64400000, 22),
    (0x7f000000, 24),
    (0xa9fe0000, 16),
    (0xac100000, 20),
    (0xc0000000, 8),
    (0xc0000000, 3),
    (0xc0000008, 0),
    (0xc0000009, 0),
    (0xc000000a, 0),
    (0xc00000aa, 0),
    (0xc00000ab, 0),
    (0xc0000200, 8),
    (0xc01fc400, 8),
    (0xc034c100, 8),
    (0xc0586300, 8),
    (0xc0a80000, 16),
    (0xc0af3000, 8),
    (0xc6120000, 17),
    (0xc6336400, 8),
    (0xcb007100, 8),
    (0xf0000000, 28),
    (0xffffffff, 0),
];

const V6: &[(u128, u8)] = &[
    (0x00000000000000000000000000000001, 0),
    (0x00000000000000000000000000000000, 0),
    (0x00000000000000000000ffff00000000, 32),
    (0x0064ff9b000000000000000000000000, 32),
    (0x0064ff9b000100000000000000000000, 80),
    (0x01000000000000000000000000000000, 64),
    (0x20010000000000000000000000000000, 105),
    (0x20010000000000000000000000000000, 96),
    (0x20010001000000000000000000000001, 0),
    (0x20010001000000000000000000000002, 0),
    (0x20010002000000000000000000000000, 80),
    (0x20010003000000000000000000000000, 96),
    (0x20010004011200000000000000000000, 80),
    (0x20010010000000000000000000000000, 100),
    (0x20010020000000000000000000000000, 100),
    (0x20010db8000000000000000000000000, 96),
    (0x20020000000000000000000000000000, 112),
    (0x2620004f800000000000000000000000, 80),
    (0xfc000000000000000000000000000000, 121),
    (0xfe800000000000000000000000000000, 118),
];

impl TestCase {
    // Internal address fields are choices but have no independent copy spans.
    fn address_field(&self, bits: u8) -> u128 {
        let mask = (1u128 << bits) - 1;
        if bits <= 64 {
            self.raw_integer(0, mask as i128, false) as u128
        } else {
            u128::try_from(self.raw_big_integer(IBig::ZERO, IBig::from(mask), false)).unwrap()
        }
    }

    /// Draw from the whole IPv4 space or a special-purpose network.
    pub fn ipv4(&self) -> Ipv4Addr {
        if self.address_field(1) == 0 {
            return Ipv4Addr::from(std::array::from_fn::<_, 4, _>(|_| {
                self.address_field(8) as u8
            }));
        }
        let (base, bits) = V4[self.raw_integer(0, V4.len() as i128 - 1, false) as usize];
        Ipv4Addr::from(base + self.address_field(bits) as u32)
    }

    /// Draw any address in a canonical network, including its endpoints.
    pub fn ipv4_in(&self, network: Ipv4Addr, prefix: u8) -> Ipv4Addr {
        assert!(prefix <= 32, "invalid IPv4 prefix");
        let base = i128::from(u32::from(network));
        let mask = (1i128 << (32 - prefix)) - 1;
        assert_eq!(base & mask, 0, "network includes host bits");
        Ipv4Addr::from(self.raw_integer(base, base + mask, false) as u32)
    }

    /// Draw an IPv6 address, retaining all 128 bits of the network and host.
    pub fn ipv6(&self) -> Ipv6Addr {
        if self.address_field(1) == 0 {
            return Ipv6Addr::from((self.address_field(64) << 64) | self.address_field(64));
        }
        let (base, bits) = V6[self.raw_integer(0, V6.len() as i128 - 1, false) as usize];
        Ipv6Addr::from(base + self.address_field(bits))
    }

    /// Return the network-order bytes. With no version the bits are unrestricted,
    /// except that an all-zero value requires the explicit nil branch.
    pub fn uuid_bytes(&self, version: Option<u8>, allow_nil: bool) -> [u8; 16] {
        assert!(
            matches!(version, None | Some(1..=5)),
            "invalid UUID version"
        );
        assert!(
            !allow_nil || version.is_none(),
            "nil UUID cannot carry a version"
        );
        if allow_nil && self.raw_flag(0.1) {
            return [0; 16];
        }
        let mut x = (self.address_field(64) << 64) | self.address_field(64);
        if let Some(v) = version {
            x &= !((15u128 << 76) | (3u128 << 62));
            x |= (u128::from(v) << 76) | (2u128 << 62);
        } else if x == 0 {
            x = 1;
        }
        x.to_be_bytes()
    }
}
