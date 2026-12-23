"""Lossless JSON tags and deterministic choice blobs."""
import base64
from dataclasses import dataclass
import struct
import zlib
from .short_deflate import compress

MAX_BODY = 64 << 20


@dataclass(frozen=True)
class _RawText:
    """Complete u32 text field which cannot satisfy a Unicode draw."""
    data: bytes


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


def node_values(nodes):
    """Recover typed tape values from the lossless observation representation."""
    result = []
    for node in nodes:
        value = node["value"]
        if node["type"] == "float" and isinstance(value, list):
            value, = struct.unpack("<d", struct.pack("<Q", value[1]))
        if node["type"] == "clone":
            value = tuple(node_values(value))
        result.append(value)
    return result


def blob(choices):
    data = b"\0" + _records_bytes(choices)
    if len(data)-1 > MAX_BODY:
        raise ValueError("choice body too large")
    packed = compress(data[1:])
    if len(packed) < len(data)-1 <= MAX_BODY:
        data = b"\1" + packed
    return base64.b64encode(data).decode()


def _records_bytes(choices):
    data = bytearray(struct.pack("<I", len(choices)))
    for v in choices:
        if type(v) is bool:
            data.extend([1, v])
        elif type(v) is int:
            size = (v if v >= 0 else ~v).bit_length() // 8 + 1
            data.extend(struct.pack("<BBI", 0, 10, size))
            data.extend(v.to_bytes(size, "little", signed=True))
        elif type(v) is float:
            data.extend(struct.pack("<Bd", 2, v))
        elif type(v) is tuple:
            data.append(5)
            data.extend(_records_bytes(v))
        elif type(v) is bytes:
            data.extend(struct.pack("<BI", 3, len(v)))
            data.extend(v)
        elif type(v) is _RawText:
            data.extend(struct.pack("<BI", 4, len(v.data)//4))
            data.extend(v.data)
        elif type(v) is str:
            data.extend(struct.pack("<BI", 4, len(v)))
            data.extend(v.encode("utf-32-le"))
        else:
            raise ValueError("unsupported replay type")
    return data


def choices(encoded):
    data = base64.b64decode(encoded, validate=True)
    if data[:1] == b"\1":
        stream = zlib.decompressobj()
        try:
            body = stream.decompress(data[1:], MAX_BODY + 1)
        except zlib.error as error:
            raise ValueError("invalid compressed blob") from error
        if len(body) > MAX_BODY or not stream.eof:
            raise ValueError("invalid compressed payload")
        data = b"\0" + body
    if not 5 <= len(data) <= MAX_BODY+1 or data[0]:
        raise ValueError("expected raw blob")
    return _records(data, 1, 0)[0]


def _records(data, pos, depth):
    if depth > 100 or pos+4 > len(data):
        raise ValueError("invalid choice list")
    count, = struct.unpack_from("<I", data, pos)
    pos += 4
    result = []
    for _ in range(count):
        tag = data[pos:pos+1]
        if tag == bytes([5]):
            children, pos = _records(data, pos+1, depth+1)
            result.append(tuple(children))
            continue
        if tag == b"\x02":
            if len(data)-pos < 9:
                raise ValueError("truncated float")
            result.append(struct.unpack_from("<d", data, pos+1)[0])
            pos += 9
            continue
        if tag in (b"\x03", b"\x04"):
            if len(data)-pos < 5:
                raise ValueError("missing sequence length")
            n, = struct.unpack_from("<I", data, pos+1)
            pos += 5
            end = pos + (n if tag == b"\x03" else 4*n)
            if end > len(data):
                raise ValueError("truncated sequence")
            raw = data[pos:end]
            if tag == b"\x04":
                try:
                    raw = raw.decode("utf-32-le")
                except UnicodeDecodeError:
                    # V1 accepts non-scalar u32s in unused fields.
                    raw = _RawText(raw)
            result.append(raw)
            pos = end
            continue
        pair = data[pos:pos+2]
        pos += 2
        if len(pair) == 2 and pair[0] == 1:
            result.append(bool(pair[1]))
        elif len(pair) == 2 and pair[0] == 0 and pair[1] <= 10:
            sub = pair[1]
            if sub == 10:
                size = int.from_bytes(data[pos:pos+4], "little")
                pos += 4
            else:
                size = 1 << (sub % 5)
            if size > len(data) - pos:
                raise ValueError("truncated integer")
            result.append(int.from_bytes(data[pos:pos+size], "little", signed=sub < 5 or sub == 10))
            pos += size
        else:
            raise ValueError("invalid choice")
    return result, pos
