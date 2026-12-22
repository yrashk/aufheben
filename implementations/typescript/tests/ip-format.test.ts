import { describe, expect, it } from "vitest";
import { formatIPv6 } from "../dist/addresses.js";
const formatIpv6 = (bytes: Uint8Array) =>
  formatIPv6(BigInt("0x" + Buffer.from(bytes).toString("hex")));
describe("formatIpv6", () => {
  const ip = (...groups: number[]): Uint8Array => {
    const bytes = new Uint8Array(16);
    groups.forEach((g, i) => new DataView(bytes.buffer).setUint16(i * 2, g));
    return bytes;
  };

  it("renders groups as lowercase hex without leading zeros", () => {
    expect(formatIpv6(ip(0x2001, 0xdb8, 1, 2, 3, 4, 5, 0xabcd))).toBe("2001:db8:1:2:3:4:5:abcd");
  });

  it("compresses the longest zero run, leftmost on ties", () => {
    expect(formatIpv6(ip(1, 0, 0, 2, 0, 0, 0, 3))).toBe("1:0:0:2::3");
    expect(formatIpv6(ip(1, 0, 0, 2, 0, 0, 3, 4))).toBe("1::2:0:0:3:4");
  });

  it("does not compress a lone zero group", () => {
    expect(formatIpv6(ip(1, 0, 2, 3, 4, 5, 6, 7))).toBe("1:0:2:3:4:5:6:7");
  });

  it("compresses leading, trailing and full runs", () => {
    expect(formatIpv6(ip(0, 0, 0, 0, 0, 0, 0, 1))).toBe("::1");
    expect(formatIpv6(ip(1, 0, 0, 0, 0, 0, 0, 0))).toBe("1::");
    expect(formatIpv6(ip(0, 0, 0, 0, 0, 0, 0, 0))).toBe("::");
  });

  it("renders the IPv4-mapped range in mixed notation", () => {
    expect(formatIpv6(ip(0, 0, 0, 0, 0, 0xffff, 0xc0a8, 0x0001))).toBe("::ffff:192.168.0.1");
  });
});
