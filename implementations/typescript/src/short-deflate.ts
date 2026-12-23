// Single-block V1 writer following miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951.
const lengths = [
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67,
  83, 99, 115, 131, 163, 195, 227, 258,
];
const distances = [
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
];
const order = [
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
];
type Token = [number, number, number];

function widths(symbols: number[], minimum: number, limit = 15) {
  const counts: number[] = Array(
    Math.max(minimum, 1 + Math.max(...symbols)),
  ).fill(0);
  for (const x of symbols) counts[x]++;
  const result = counts.map(() => 0);
  const q = counts.flatMap((weight, serial) =>
    weight ? [{ weight, serial, leaves: [serial] }] : [],
  );
  if (q.length === 1) result[q[0].serial] = 1;
  for (let serial = counts.length; q.length > 1; serial++) {
    q.sort((a, b) => a.weight - b.weight || a.serial - b.serial);
    const [a, b] = q.splice(0, 2);
    const leaves = a.leaves.concat(b.leaves);
    for (const i of leaves) result[i]++;
    q.push({ weight: a.weight + b.weight, serial, leaves });
  }
  if (Math.max(...result) > limit) {
    // Count deepest-level slots after clamping. Each split lets us retire
    // one excess slot without changing the number of symbols.
    const histogram: number[] = Array(limit + 1).fill(0);
    const ranked = counts.flatMap((n, i) => (n ? [i] : []));
    let occupied = 0;
    for (const i of ranked) {
      const w = Math.min(result[i], limit);
      histogram[w]++;
      occupied += 1 << (limit - w);
    }
    for (; occupied > 1 << limit; occupied--) {
      let w = limit - 1;
      while (!histogram[w]) w--;
      histogram[limit]--;
      histogram[w]--;
      histogram[w + 1] += 2;
    }
    // miniz_oxide assigns shorter widths to higher symbols on a tie.
    ranked.sort((a, b) => counts[a] - counts[b] || a - b);
    for (let w = 1; w <= limit; w++)
      for (let n = 0; n < histogram[w]; n++) result[ranked.pop()!] = w;
  }
  return result;
}

function codes(sizes: number[]) {
  const result = sizes.map(() => 0);
  let next = 0;
  for (let w = 1; w <= Math.max(...sizes); w++) {
    next <<= 1;
    sizes.forEach((v, i) => {
      if (v === w) result[i] = next++;
    });
  }
  return result;
}

function runs(sizes: number[]) {
  const packed: Token[] = [];
  for (let i = 0; i < sizes.length;) {
    const start = i,
      w = sizes[i];
    while (sizes[i] === w) i++;
    let n = i - start;
    if (w) {
      packed.push([w, 0, 0]);
      n--;
    }
    while (n >= 3) {
      const k = Math.min(n, w ? 6 : 138);
      packed.push(
        w ? [16, k - 3, 2] : k <= 10 ? [17, k - 3, 3] : [18, k - 11, 7],
      );
      n -= k;
    }
    while (n-- > 0) packed.push([w, 0, 0]);
  }
  return packed;
}

export function shortDeflate(data: Buffer) {
  if (data.length > 8192) throw RangeError("short deflate limit");
  const output = [0x78, 0x9c];
  let pending = 0,
    count = 0;
  function bits(n: number, width: number) {
    pending |= n << count;
    count += width;
    while (count >= 8) {
      output.push(pending & 255);
      pending >>>= 8;
      count -= 8;
    }
  }
  function code(n: number, width: number) {
    while (width) bits((n >>> --width) & 1, 1);
  }
  // Body offset zero is the empty chain. A matching suffix consumes
  // the rest of a group even if the full comparison cannot improve.
  const prior = new Uint16Array(data.length);
  const heads = new Map<number, number>();
  for (let i = 1; i + 2 < data.length; i++) {
    const key = ((data[i] << 10) ^ (data[i + 1] << 5) ^ data[i + 2]) & 32767;
    prior[i] = heads.get(key) ?? 0;
    heads.set(key, i);
  }
  function match(i: number, length: number) {
    const limit = Math.min(258, data.length - i);
    let distance = 0;
    let j = i;
    for (
      let groups = length < 32 ? 43 : 11;
      groups && length < limit;
      groups--
    ) {
      for (let probe = 0; probe < 3; probe++) {
        j = prior[j];
        if (!j) return { length, distance };
        if (
          data[i + length - 1] !== data[j + length - 1] ||
          data[i + length] !== data[j + length]
        )
          continue;
        let k = 0;
        while (k < limit && data[j + k] === data[i + k]) k++;
        if (k > length) {
          length = k;
          distance = i - j;
        }
        break;
      }
    }
    return { length, distance };
  }
  const slot = (table: number[], n: number) =>
    table.findLastIndex((x) => x <= n);
  const items: Token[] = [];
  for (let i = 0; i < data.length;) {
    let { length: n, distance: d } = match(i, 2);
    while (d && n < 128) {
      const longer = match(i + 1, n);
      if (!longer.distance) break;
      items.push([data[i++], 0, 0]);
      n = longer.length;
      d = longer.distance;
    }
    if (!d) items.push([data[i++], 0, 0]);
    else {
      items.push([257 + slot(lengths, n), n, d]);
      i += n;
    }
  }
  items.push([256, 0, 0]);
  let lit: number[], dist: number[];
  if (data.length < 48) {
    bits(3, 3);
    lit = Array.from({ length: 288 }, (_, i) =>
      i < 144 ? 8 : i < 256 ? 9 : i < 280 ? 7 : 8,
    );
    dist = Array(32).fill(5);
  } else {
    lit = widths(
      items.map(([v]) => v),
      257,
    );
    dist = widths(
      items.flatMap(([, , d]) => (d ? [slot(distances, d)] : [])),
      1,
    );
    const packed = runs([...lit, ...dist]);
    const sizes = widths(
      packed.map(([v]) => v),
      19,
      7,
    );
    const table = codes(sizes);
    const n = Math.max(4, 1 + order.findLastIndex((i) => sizes[i] > 0));
    bits(5, 3);
    bits(lit.length - 257, 5);
    bits(dist.length - 1, 5);
    bits(n - 4, 4);
    for (const i of order.slice(0, n)) bits(sizes[i], 3);
    for (const [v, x, w] of packed) {
      code(table[v], sizes[v]);
      bits(x, w);
    }
  }
  const literals = codes(lit),
    offsets = codes(dist);
  for (const [v, n, d] of items) {
    code(literals[v], lit[v]);
    if (!d) continue;
    const i = v - 257,
      j = slot(distances, d);
    bits(n - lengths[i], i === 28 ? 0 : Math.max(0, (i >> 2) - 1));
    code(offsets[j], dist[j]);
    bits(d - distances[j], Math.max(0, (j >> 1) - 1));
  }
  if (count) output.push(pending);
  let a = 1,
    b = 0;
  for (const x of data) {
    a = (a + x) % 65521;
    b = (b + a) % 65521;
  }
  return Buffer.from([...output, b >> 8, b & 255, a >> 8, a & 255]);
}
