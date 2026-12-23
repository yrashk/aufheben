using I = System.Numerics.BigInteger;
namespace Hegel;

internal static class Blob
{
    public static string Encode(object[] values, bool compress = true)
    {
        using var bytes = new MemoryStream();
        using var writer = new BinaryWriter(bytes);
        writer.Write((byte)0);
        Write(writer, values);
        if (compress && bytes.Length-1 <= (64 << 20))
        {
            if (bytes.Length - 1 <= ShortDeflate.MaxBody && ShortDeflate.Pack(bytes.ToArray()) is byte[] block)
                return Convert.ToBase64String(block);
            using var packed = new MemoryStream();
            packed.WriteByte(1);
            using (var z = new System.IO.Compression.ZLibStream(packed, System.IO.Compression.CompressionLevel.Optimal, true))
                z.Write(bytes.GetBuffer(), 1, (int)bytes.Length-1);
            if (packed.Length < bytes.Length) return Convert.ToBase64String(packed.ToArray());
        }
        return Convert.ToBase64String(bytes.ToArray());
    }

    static void Write(BinaryWriter writer, object[] values)
    {
        writer.Write(values.Length);
        foreach (var x in values)
        {
            if (x is CloneRecord branch) { writer.Write((byte)5); Write(writer, branch.Children); }
            else if (x is bool b) { writer.Write((byte)1); writer.Write(b); }
            else if (x is double d) { writer.Write((byte)2); writer.Write(d); }
            else if (x is byte[] binary)
            {
                writer.Write((byte)3);
                writer.Write(binary.Length);
                writer.Write(binary);
            }
            else if (x is string text)
            {
                writer.Write((byte)4);
                writer.Write(text.EnumerateRunes().Count());
                foreach (var cp in text.EnumerateRunes()) writer.Write(cp.Value);
            }
            else
            {
                var data = ((I)x).ToByteArray();
                writer.Write((byte)0); writer.Write((byte)10);
                writer.Write(data.Length); writer.Write(data);
            }
        }
    }

    public static object[] Decode(string blob)
    {
        try { return Parse(blob); }
        catch (Exception ex) when (ex is FormatException or EndOfStreamException or InvalidDataException)
        {
            throw new DidNotReproduceException("Malformed choice tape");
        }
    }

    // ZLibStream can return partial data if the source ends early. Requiring
    // a complete stream lets zlib validate its own trailer before any suffix.
    sealed class CompressedInput(byte[] data) : MemoryStream(data, 1, data.Length - 1)
    {
        public override int Read(byte[] buffer, int offset, int count)
        {
            if (count > 0 && Position == Length) throw new EndOfStreamException();
            return base.Read(buffer, offset, count);
        }
        public override int Read(Span<byte> buffer)
        {
            if (!buffer.IsEmpty && Position == Length) throw new EndOfStreamException();
            return base.Read(buffer);
        }
    }
    static byte[] Inflate(byte[] bytes)
    {
        if (bytes.Length < 7) throw new DidNotReproduceException("Short compressed tape");
        using var input = new CompressedInput(bytes);
        using var z = new System.IO.Compression.ZLibStream(input, System.IO.Compression.CompressionMode.Decompress);
        using var raw = new MemoryStream();
        raw.WriteByte(0);
        byte[] buffer = new byte[8192];
        int n;
        while ((n = z.Read(buffer)) > 0)
        {
            if (raw.Length + n > 16 * 1024 * 1024)
                throw new DidNotReproduceException("Expanded tape exceeds 16 MiB");
            raw.Write(buffer, 0, n);
        }
        return raw.ToArray();
    }

    static object[] Parse(string blob)
    {
        var bytes = Convert.FromBase64String(blob);
        if (Convert.ToBase64String(bytes) != blob) throw new DidNotReproduceException("Invalid base64");
        if (bytes.Length > 0 && bytes[0] == 1)
        {
            bytes = Inflate(bytes);
        }
        using var r = new BinaryReader(new MemoryStream(bytes));
        if (r.ReadByte() != 0) throw new DidNotReproduceException("Expected raw deterministic tape");
        return Records(r, bytes.Length, 0);
    }

    internal sealed record CloneRecord(object[] Children);
    // A complete tape may have an unused text suffix outside the scalar domain.
    // Keep it distinct from a string so Sized<string> rejects any attempt to draw it.
    private sealed record NonScalarText;

    private static object[] Records(BinaryReader r, int length, int depth)
    {
        if (depth > 100) throw new DidNotReproduceException("Invalid clone depth");
        int count = r.ReadInt32();
        if (count < 0) throw new DidNotReproduceException("Invalid count");
        List<object> values = [];
        for (int i = 0; i < count; i++)
        {
            int tag = r.ReadByte(), sub = r.ReadByte();
            if (tag == 5)
            {
                r.BaseStream.Position--;
                values.Add(new CloneRecord(Records(r, length, depth+1)));
            }
            else if (tag == 1) values.Add(sub != 0);
            else if (tag == 2) { r.BaseStream.Position--; values.Add(r.ReadDouble()); }
            else if (tag is 3 or 4)
            {
                r.BaseStream.Position--;
                int n = r.ReadInt32();
                if (n < 0 || (tag == 3 ? n : 4L*n) > length - r.BaseStream.Position)
                    throw new DidNotReproduceException("Invalid string length");
                if (tag == 3) values.Add(r.ReadBytes(n));
                else
                {
                    System.Text.StringBuilder? text = new();
                    for (int j = 0; j < n; j++)
                    {
                        int cp = r.ReadInt32();
                        if (!System.Text.Rune.IsValid(cp)) text = null;
                        text?.Append(char.ConvertFromUtf32(cp));
                    }
                    values.Add(text is null ? new NonScalarText() : text.ToString());
                }
            }
            else if (tag == 0 && sub <= 10)
            {
                int size = sub == 10 ? r.ReadInt32() : 1 << (sub % 5);
                if (size < 0 || size > length - r.BaseStream.Position)
                    throw new DidNotReproduceException("Invalid integer length");
                values.Add(new I(r.ReadBytes(size), isUnsigned: sub >= 5 && sub < 10));
            }
            else throw new DidNotReproduceException("Unknown choice");
        }
        return values.ToArray();
    }
}
