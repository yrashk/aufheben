import { shortDeflate } from "./short-deflate.js";
import { deflateSync, inflateSync } from "node:zlib";
export type Choice = bigint | boolean | string | Uint8Array | { bits: bigint };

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
      raw.length <= 65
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
    // Node's info option returns both the output and the consumed byte count.
    const inflated = inflateSync(payload, {
      maxOutputLength: 64 << 20,
      info: true,
    }) as unknown as {
      buffer: Buffer;
      engine: { bytesWritten: number };
    };
    if (inflated.engine.bytesWritten !== payload.length)
      throw Error("trailing compressed data");
    data = Buffer.concat([Buffer.of(0), inflated.buffer]);
  }
  let pos = 5;
  const out: Choice[] = [];
  for (let i = 0; i < data.readUInt32LE(1); i++) {
    const tag = data[pos++];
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
        let s = "";
        for (; pos < end; pos += 4)
          s += String.fromCodePoint(data.readUInt32LE(pos));
        out.push(s);
      }
      pos = end;
      continue;
    }
    const sub = data[pos++];
    if (tag === 1 && (sub === 0 || sub === 1)) {
      out.push(!!sub);
      continue;
    }
    if (tag !== 0 || sub !== 10 || pos + 4 > data.length)
      throw Error("invalid choice");
    const n = data.readUInt32LE(pos);
    pos += 4;
    if (!n || n > data.length - pos) throw Error("truncated integer");
    let x = data[pos + n - 1] >= 128 ? -1n : 0n;
    for (let j = n - 1; j >= 0; j--) x = (x << 8n) | BigInt(data[pos + j]);
    out.push(x);
    pos += n;
  }
  if (pos !== data.length) throw Error("trailing bytes");
  if (encode(out, false) !== data.toString("base64"))
    throw Error("noncanonical blob");
  return out;
}
