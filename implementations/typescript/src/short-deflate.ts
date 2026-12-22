// Node's bundled zlib can skip three-byte matches. For small tapes use
// RFC 1951 fixed codes with a one-byte lazy longest-match search.
export function shortDeflate(data: Buffer) {
  if (data.length > 64) throw RangeError("short deflate limit");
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
  function match(i: number) {
    let length = 2,
      distance = 0;
    for (let j = i - 1; j > 0; --j) {
      let k = 0;
      while (i + k < data.length && data[j + k] === data[i + k]) k++;
      if (k > length) {
        length = k;
        distance = i - j;
      }
    }
    return { length, distance };
  }
  function slot(
    value: number,
    bases: number[],
    group: number,
    offset: number,
    width: number,
  ) {
    const index = bases.findLastIndex((base) => base <= value);
    code(index + offset, width);
    bits(value - bases[index], Math.max(0, Math.floor(index / group) - 1));
  }
  bits(3, 3);
  for (let i = 0; i < data.length;) {
    const { length, distance } = match(i);
    if (!distance || (length < 16 && match(i + 1).length > length)) {
      const n = data[i++];
      if (n < 144) code(48 + n, 8);
      else code(256 + n, 9);
    } else {
      slot(
        length,
        [
          3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51,
          59,
        ],
        4,
        1,
        7,
      );
      slot(distance, [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49], 2, 0, 5);
      i += length;
    }
  }
  code(0, 7);
  if (count) output.push(pending);
  let a = 1,
    b = 0;
  for (const x of data) {
    a = (a + x) % 65521;
    b = (b + a) % 65521;
  }
  return Buffer.from([...output, b >> 8, b & 255, a >> 8, a & 255]);
}
