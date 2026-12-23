import type { Node } from "./index.js";
import { shortDeflate } from "./short-deflate.js";
import { deflateSync, inflateSync } from "node:zlib";
// A V1 text record can carry arbitrary u32 words in an unused suffix.
// Keep non-scalar records distinct from both drawable strings and bytes.
export type Choice = bigint | boolean | string | Uint8Array | { bits: bigint }
  | { clone: Choice[] } | { rawText: Uint8Array };

export function choicesOf(nodes: Node[]): Choice[] {
  return nodes.map(n => n.type === "clone" ? { clone: choicesOf(n.value) } : n.value);
}

function count(n: number) {
  const bytes = Buffer.alloc(4);
  bytes.writeUInt32LE(n);
  return bytes;
}
export function encode(choices: Choice[], compress = true) {
  const parts = [Buffer.of(0), count(choices.length)];
  for (const x of choices) {
    if (typeof x === "boolean") {
      parts.push(Buffer.of(1, Number(x)));
      continue;
    }
    if (typeof x === "string") {
      const chars = [...x],
        data = Buffer.alloc(chars.length * 4);
      chars.forEach((c, i) => data.writeUInt32LE(c.codePointAt(0)!, 4 * i));
      parts.push(Buffer.of(4), count(chars.length), data);
      continue;
    }
    if (x instanceof Uint8Array) {
      parts.push(Buffer.of(3), count(x.length), Buffer.from(x));
      continue;
    }
    if (typeof x === "object") {
      if ("rawText" in x) {
        if (x.rawText.length % 4) throw Error("truncated text word");
        parts.push(Buffer.of(4), count(x.rawText.length / 4), Buffer.from(x.rawText));
        continue;
      }
      if ("clone" in x) {
        parts.push(Buffer.of(5), Buffer.from(encode(x.clone, false), "base64").subarray(1));
        continue;
      }
      const data = Buffer.alloc(8);
      data.writeBigUInt64LE(x.bits);
      parts.push(Buffer.of(2), data);
      continue;
    }
    const magnitude = x < 0n ? ~x : x;
    const size = Math.floor(magnitude.toString(2).length / 8) + 1;
    const bytes = Buffer.alloc(size);
    for (let i = 0; i < size; i++)
      bytes[i] = Number((x >> BigInt(8 * i)) & 255n);
    parts.push(Buffer.of(0, 10), count(size), bytes);
  }
  const raw = Buffer.concat(parts);
  if (compress && raw.length - 1 <= 64 << 20) {
    const packed =
      raw.length <= 8193
        ? shortDeflate(raw.subarray(1))
        : deflateSync(raw.subarray(1), { level: 6 });
    if (packed.length < raw.length - 1)
      return Buffer.concat([Buffer.of(1), packed]).toString("base64");
  }
  return raw.toString("base64");
}
export function decode(blob: string): Choice[] {
  const envelope = Buffer.from(blob, "base64");
  if (
    envelope.toString("base64") !== blob ||
    envelope.length < 5 ||
    envelope[0] > 1
  )
    throw Error("expected deterministic failure blob");
  let data = envelope;
  if (envelope[0] === 1) {
    const payload = envelope.subarray(1);
    data = Buffer.concat([Buffer.of(0), inflateSync(payload, { maxOutputLength: 64 << 20 })]);
  }
  let pos = 1;
  function records(depth: number): Choice[] {
    if (depth > 100) throw Error("clone depth");
    const count = data.readUInt32LE(pos);
    pos += 4;
    const out: Choice[] = [];
    for (let i = 0; i < count; i++) {
      const tag = data[pos++];
      if (tag === 5) {
        out.push({ clone: records(depth+1) });
        continue;
      }
      if (tag === 2) {
        out.push({ bits: data.readBigUInt64LE(pos) });
        pos += 8;
        continue;
      }
      if (tag === 3 || tag === 4) {
        const n = data.readUInt32LE(pos);
        pos += 4;
        const end = pos + n * (tag === 3 ? 1 : 4);
        if (end > data.length) throw Error("truncated choice");
        if (tag === 3) out.push(new Uint8Array(data.subarray(pos, end)));
        else {
          const start = pos;
          let s = "";
          for (; pos < end; pos += 4) {
            const cp = data.readUInt32LE(pos);
            if (cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff)) break;
            s += String.fromCodePoint(cp);
          }
          out.push(pos === end ? s : { rawText: data.subarray(start, end) });
        }
        pos = end;
        continue;
      }
      const sub = data[pos++];
      if (tag === 1 && sub !== undefined) {
        out.push(!!sub);
        continue;
      }
      if (tag !== 0 || sub === undefined || sub > 10) throw Error("invalid choice");
      const n = sub === 10 ? data.readUInt32LE(pos) : 1 << (sub % 5);
      if (sub === 10) pos += 4;
      if (n > data.length - pos) throw Error("truncated integer");
      const negative = n > 0 && (sub < 5 || sub === 10) && data[pos + n - 1] >= 128;
      let x = negative ? -1n : 0n;
      for (let j = n - 1; j >= 0; j--) x = (x << 8n) | BigInt(data[pos + j]);
      out.push(x);
      pos += n;
    }
    return out;
  }
  return records(0);
}
