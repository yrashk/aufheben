# frozen_string_literal: true

module Hegel
  module Addresses
    # Network bases and counts of host bits, in libhegel special.rs order.
    V4 = [
      [0x00000000, 24].freeze,
      [0x0a000000, 24].freeze,
      [0x64400000, 22].freeze,
      [0x7f000000, 24].freeze,
      [0xa9fe0000, 16].freeze,
      [0xac100000, 20].freeze,
      [0xc0000000, 8].freeze,
      [0xc0000000, 3].freeze,
      [0xc0000008, 0].freeze,
      [0xc0000009, 0].freeze,
      [0xc000000a, 0].freeze,
      [0xc00000aa, 0].freeze,
      [0xc00000ab, 0].freeze,
      [0xc0000200, 8].freeze,
      [0xc01fc400, 8].freeze,
      [0xc034c100, 8].freeze,
      [0xc0586300, 8].freeze,
      [0xc0a80000, 16].freeze,
      [0xc0af3000, 8].freeze,
      [0xc6120000, 17].freeze,
      [0xc6336400, 8].freeze,
      [0xcb007100, 8].freeze,
      [0xf0000000, 28].freeze,
      [0xffffffff, 0].freeze,
    ].freeze
    V6 = [
      [0x00000000000000000000000000000001, 0].freeze,
      [0x00000000000000000000000000000000, 0].freeze,
      [0x00000000000000000000ffff00000000, 32].freeze,
      [0x0064ff9b000000000000000000000000, 32].freeze,
      [0x0064ff9b000100000000000000000000, 80].freeze,
      [0x01000000000000000000000000000000, 64].freeze,
      [0x20010000000000000000000000000000, 105].freeze,
      [0x20010000000000000000000000000000, 96].freeze,
      [0x20010001000000000000000000000001, 0].freeze,
      [0x20010001000000000000000000000002, 0].freeze,
      [0x20010002000000000000000000000000, 80].freeze,
      [0x20010003000000000000000000000000, 96].freeze,
      [0x20010004011200000000000000000000, 80].freeze,
      [0x20010010000000000000000000000000, 100].freeze,
      [0x20010020000000000000000000000000, 100].freeze,
      [0x20010db8000000000000000000000000, 96].freeze,
      [0x20020000000000000000000000000000, 112].freeze,
      [0x2620004f800000000000000000000000, 80].freeze,
      [0xfc000000000000000000000000000000, 121].freeze,
      [0xfe800000000000000000000000000000, 118].freeze,
    ].freeze

    module_function

    def special(tc, networks)
      base, bits = networks[tc.raw_integer(0, networks.length - 1)]
      base + tc.raw_integer(0, (1 << bits) - 1)
    end

    def ipv4(tc, base = nil, prefix = nil)
      if base
        value = tc.raw_integer(base, base + (1 << (32 - prefix)) - 1)
      elsif tc.raw_integer(0, 1).zero?
        return Array.new(4) { tc.raw_integer(0, 255) }.join(".")
      else
        value = special(tc, V4)
      end
      [value].pack("N").bytes.join(".")
    end

    def words(tc)
      (tc.raw_integer(0, Stream::MASK) << 64) | tc.raw_integer(0, Stream::MASK)
    end

    def ipv6(tc)
      tc.raw_integer(0, 1).zero? ? words(tc) : special(tc, V6)
    end

    def uuid(tc, version, allow_nil)
      return "0" * 32 if allow_nil && tc.boolean(0.1)
      value = words(tc)
      if version.zero?
        value = 1 if value.zero?
      else
        value = (value & ~(15 << 76)) | (version << 76)
        value = (value & ~(3 << 62)) | (2 << 62)
      end
      "%032x" % value
    end
  end
end
