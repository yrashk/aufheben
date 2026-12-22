import type { TestCase } from "./index.js";
// Ordered special networks from libhegel special.rs. Each pair holds
// the network base and the number of variable low bits.

const networks4 = [
  [0x00000000n, 24n],
  [0x0a000000n, 24n],
  [0x64400000n, 22n],
  [0x7f000000n, 24n],
  [0xa9fe0000n, 16n],
  [0xac100000n, 20n],
  [0xc0000000n, 8n],
  [0xc0000000n, 3n],
  [0xc0000008n, 0n],
  [0xc0000009n, 0n],
  [0xc000000an, 0n],
  [0xc00000aan, 0n],
  [0xc00000abn, 0n],
  [0xc0000200n, 8n],
  [0xc01fc400n, 8n],
  [0xc034c100n, 8n],
  [0xc0586300n, 8n],
  [0xc0a80000n, 16n],
  [0xc0af3000n, 8n],
  [0xc6120000n, 17n],
  [0xc6336400n, 8n],
  [0xcb007100n, 8n],
  [0xf0000000n, 28n],
  [0xffffffffn, 0n],
] as const;
const networks6 = [
  [0x00000000000000000000000000000001n, 0n],
  [0x00000000000000000000000000000000n, 0n],
  [0x00000000000000000000ffff00000000n, 32n],
  [0x0064ff9b000000000000000000000000n, 32n],
  [0x0064ff9b000100000000000000000000n, 80n],
  [0x01000000000000000000000000000000n, 64n],
  [0x20010000000000000000000000000000n, 105n],
  [0x20010000000000000000000000000000n, 96n],
  [0x20010001000000000000000000000001n, 0n],
  [0x20010001000000000000000000000002n, 0n],
  [0x20010002000000000000000000000000n, 80n],
  [0x20010003000000000000000000000000n, 96n],
  [0x20010004011200000000000000000000n, 80n],
  [0x20010010000000000000000000000000n, 100n],
  [0x20010020000000000000000000000000n, 100n],
  [0x20010db8000000000000000000000000n, 96n],
  [0x20020000000000000000000000000000n, 112n],
  [0x2620004f800000000000000000000000n, 80n],
  [0xfc000000000000000000000000000000n, 121n],
  [0xfe800000000000000000000000000000n, 118n],
] as const;
function special(tc: TestCase, networks: readonly (readonly [bigint, bigint])[]) {
  const [base, bits] = networks[Number(tc.integer(0n, BigInt(networks.length - 1)))];
  return base + tc.integer(0n, (1n << bits) - 1n);
}
export function ipv4(tc: TestCase, base?: number, prefix = 0) {
  let addr: bigint;
  if (base !== undefined)
    addr = tc.integer(BigInt(base), BigInt(base) + (1n << BigInt(32 - prefix)) - 1n);
  else if (tc.integer(0n, 1n) === 0n)
    return Array.from({ length: 4 }, () => tc.integer(0n, 255n)).join(".");
  else addr = special(tc, networks4);
  return [24n, 16n, 8n, 0n].map((n) => (addr >> n) & 255n).join(".");
}
export function ipv6(tc: TestCase) {
  const max = (1n << 64n) - 1n;
  return tc.integer(0n, 1n) === 0n
    ? (tc.integer(0n, max) << 64n) | tc.integer(0n, max)
    : special(tc, networks6);
}
export function formatIPv6(value: bigint) {
  if (value >> 32n === 65535n)
    return "::ffff:" + [24n, 16n, 8n, 0n].map((n) => (value >> n) & 255n).join(".");
  const parts = Array.from({ length: 8 }, (_, i) =>
    ((value >> BigInt(112 - i * 16)) & 65535n).toString(16),
  );
  let start = -1,
    length = 1;
  for (let i = 0; i < 8; i++) {
    if (parts[i] !== "0") continue;
    let j = i + 1;
    while (parts[j] === "0") j++;
    if (j - i > length) {
      start = i;
      length = j - i;
    }
    i = j - 1;
  }
  return start < 0
    ? parts.join(":")
    : parts.slice(0, start).join(":") + "::" + parts.slice(start + length).join(":");
}
