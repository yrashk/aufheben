"""Lossless JSON tags and deterministic choice blobs."""
import base64
import struct
import zlib

MAX_BODY = 64 << 20


def encode(x):
    if type(x) is int and abs(x) >= 1 << 63:
        return ["integer", str(x)]
    if isinstance(x, bytes):
        return ["bytes", base64.b64encode(x).decode()]
    if isinstance(x, set):
        return ["set", encode(sorted(x))]
    if isinstance(x, dict):
        return {k: encode(v) for k, v in x.items()}
    if isinstance(x, (list, tuple)):
        return list(map(encode, x))
    return x


def decode(x):
    if isinstance(x, list):
        if len(x) == 2 and x[0] == "integer":
            n = int(x[1])
            if encode(n) != x:
                raise ValueError("invalid tagged integer")
            return n
        return list(map(decode, x))
    if isinstance(x, dict):
        return {k: decode(v) for k, v in x.items()}
    return x


def blob(choices):
    data = bytearray(struct.pack("<BI", 0, len(choices)))
    for v in choices:
        if type(v) is bool:
            data.extend([1, v])
        elif type(v) is int:
            size = (v if v >= 0 else ~v).bit_length() // 8 + 1
            data.extend(struct.pack("<BBI", 0, 10, size))
            data.extend(v.to_bytes(size, "little", signed=True))
        else:
            raise ValueError("unsupported replay type")
    packed = zlib.compress(data[1:])
    if len(packed) < len(data)-1 <= MAX_BODY:
        data = b"\1" + packed
    return base64.b64encode(data).decode()


def choices(encoded):
    data = base64.b64decode(encoded, validate=True)
    if data[:1] == b"\1":
        stream = zlib.decompressobj()
        try:
            body = stream.decompress(data[1:], MAX_BODY + 1)
        except zlib.error as error:
            raise ValueError("invalid compressed blob") from error
        if len(body) > MAX_BODY or not stream.eof or stream.unused_data:
            raise ValueError("invalid compressed payload")
        data = b"\0" + body
    if len(data) < 5 or data[0]:
        raise ValueError("expected raw blob")
    result, pos = [], 5
    for _ in range(int.from_bytes(data[1:5], "little")):
        pair = data[pos:pos+2]
        pos += 2
        if pair in (b"\1\0", b"\1\1"):
            result.append(bool(pair[1]))
        elif pair == b"\0\n" and pos + 4 <= len(data):
            size = int.from_bytes(data[pos:pos+4], "little")
            pos += 4
            if not 0 < size <= len(data) - pos:
                raise ValueError("truncated integer")
            result.append(int.from_bytes(data[pos:pos+size], "little", signed=True))
            pos += size
        else:
            raise ValueError("invalid choice")
    if pos != len(data):
        raise ValueError("trailing bytes")
    return result
