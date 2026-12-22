using I = System.Numerics.BigInteger;
namespace Hegel;

internal static class Blob
{
    public static string Encode(object[] values)
    {
        using var bytes = new MemoryStream();
        using var writer = new BinaryWriter(bytes);
        writer.Write((byte)0);
        writer.Write(values.Length);
        foreach (var x in values)
        {
            if (x is bool b) { writer.Write((byte)1); writer.Write(b); }
            else
            {
                var data = ((I)x).ToByteArray();
                writer.Write((byte)0); writer.Write((byte)10);
                writer.Write(data.Length); writer.Write(data);
            }
        }
        return Convert.ToBase64String(bytes.ToArray());
    }

    public static object[] Decode(string blob)
    {
        var bytes = Convert.FromBase64String(blob);
        using var r = new BinaryReader(new MemoryStream(bytes));
        if (r.ReadByte() != 0) throw new DidNotReproduceException("Expected raw deterministic tape");
        int count = r.ReadInt32();
        List<object> values = [];
        for (int i = 0; i < count; i++)
        {
            int tag = r.ReadByte(), sub = r.ReadByte();
            if (tag == 1 && sub <= 1) values.Add(sub == 1);
            else if (tag == 0 && sub == 10)
            {
                int size = r.ReadInt32();
                if (size < 1 || size > bytes.Length - r.BaseStream.Position)
                    throw new DidNotReproduceException("Invalid integer length");
                values.Add(new I(r.ReadBytes(size)));
            }
            else throw new DidNotReproduceException("Unknown choice");
        }
        object[] result = values.ToArray();
        if (Encode(result) != blob) throw new DidNotReproduceException("Noncanonical tape");
        return result;
    }
}
