using System.Globalization;
using System.Text;
using System.Net;
using I = System.Numerics.BigInteger;
namespace Hegel;

public sealed class UuidGenerator : PrintableGenerator<Guid>
{
    internal UuidGenerator(int? version) : base("uuid",tc => Addresses.Uuid(tc,version))
    {
        if (version is < 1 or > 5) throw new ArgumentOutOfRangeException(nameof(version), "Uuids: Version must be in [1, 5]");
    }
    public UuidGenerator Version(int version) => new(version);
}

public sealed class IpAddressGenerator : PrintableGenerator<string>
{
    internal IpAddressGenerator(int? version) : base("ip", tc =>
        version == 4 || (version == null && tc.RawInteger(0,1).IsZero)
            ? Addresses.IPv4(tc) : FormatV6(Addresses.IPv6(tc))) {}
    public IpAddressGenerator V4() => new(4);
    public IpAddressGenerator V6() => new(6);

    // From Hegel/Generators/Strings.cs, d5c3c738, MIT (LICENSE.hegel).
    // Keep mapped addresses hexadecimal, including the final two groups.
    internal static string FormatV6(byte[] b)
    {
        var groups = new int[8];
        for (var i = 0; i < 8; i++)
        {
            groups[i] = (b[2 * i] << 8) | b[2 * i + 1];
        }
        var bestStart = -1;
        var bestLen = 1;
        for (var i = 0; i < 8;)
        {
            if (groups[i] != 0)
            {
                i++;
                continue;
            }
            var j = i;
            while (j < 8 && groups[j] == 0)
            {
                j++;
            }
            if (j - i > bestLen)
            {
                bestStart = i;
                bestLen = j - i;
            }
            i = j;
        }
        var sb = new StringBuilder();
        for (var i = 0; i < 8; i++)
        {
            if (i == bestStart)
            {
                sb.Append("::");
                i += bestLen - 1;
                continue;
            }
            if (i > 0 && sb[^1] != ':')
            {
                sb.Append(':');
            }
            sb.Append(groups[i].ToString("x", CultureInfo.InvariantCulture));
        }
        return sb.ToString();
    }
}

internal static class Addresses
{
    // libhegel special.rs network bases in sampling order and widths in bits.
    static readonly (I Base, int Width)[] V4 = [
        (I.Parse("0"), 24),
        (I.Parse("167772160"), 24),
        (I.Parse("1681915904"), 22),
        (I.Parse("2130706432"), 24),
        (I.Parse("2851995648"), 16),
        (I.Parse("2886729728"), 20),
        (I.Parse("3221225472"), 8),
        (I.Parse("3221225472"), 3),
        (I.Parse("3221225480"), 0),
        (I.Parse("3221225481"), 0),
        (I.Parse("3221225482"), 0),
        (I.Parse("3221225642"), 0),
        (I.Parse("3221225643"), 0),
        (I.Parse("3221225984"), 8),
        (I.Parse("3223307264"), 8),
        (I.Parse("3224682752"), 8),
        (I.Parse("3227017984"), 8),
        (I.Parse("3232235520"), 16),
        (I.Parse("3232706560"), 8),
        (I.Parse("3323068416"), 17),
        (I.Parse("3325256704"), 8),
        (I.Parse("3405803776"), 8),
        (I.Parse("4026531840"), 28),
        (I.Parse("4294967295"), 0),
    ];
    static readonly (I Base, int Width)[] V6 = [
        (I.Parse("1"), 0),
        (I.Parse("0"), 0),
        (I.Parse("281470681743360"), 32),
        (I.Parse("524413980667603649783483181312245760"), 32),
        (I.Parse("524413980668812575603097810486951936"), 80),
        (I.Parse("1329227995784915872903807060280344576"), 64),
        (I.Parse("42540488161975842760550356425300246528"), 105),
        (I.Parse("42540488161975842760550356425300246528"), 96),
        (I.Parse("42540488241204005274814694018844196865"), 0),
        (I.Parse("42540488241204005274814694018844196866"), 0),
        (I.Parse("42540488320432167789079031612388147200"), 80),
        (I.Parse("42540488399660330303343369205932097536"), 96),
        (I.Parse("42540488479219738492182115193345540096"), 80),
        (I.Parse("42540489429626442988779757922003451904"), 100),
        (I.Parse("42540490697277043217009159418706657280"), 100),
        (I.Parse("42540766411282592856903984951653826560"), 96),
        (I.Parse("42545680458834377588178886921629466624"), 112),
        (I.Parse("50676823637938837538472482859932188672"), 80),
        (I.Parse("334965454937798799971759379190646833152"), 121),
        (I.Parse("338288524927261089654018896841347694592"), 118),
    ];
    static I Special(TestCase tc, (I Base,int Width)[] networks)
    {
        var (basis,bits) = networks[(int)tc.RawInteger(0,networks.Length-1)];
        return basis + tc.RawInteger(0,(I.One << bits)-1);
    }

    static I Words(TestCase tc) => (tc.RawInteger(0,ulong.MaxValue) << 64) | tc.RawInteger(0,ulong.MaxValue);

    static byte[] NetworkBytes(I value,int length)
    {
        byte[] bytes = new byte[length];
        var data = value.ToByteArray(isUnsigned:true,isBigEndian:true);
        data.CopyTo(bytes,length-data.Length);
        return bytes;
    }

    internal static string IPv4(TestCase tc, I? basis = null, int prefix = 0)
    {
        I addr;
        if (basis is I start) addr = tc.RawInteger(start,start+(I.One << (32-prefix))-1);
        else if (tc.RawInteger(0,1).IsZero)
            return string.Join(".",Enumerable.Range(0,4).Select(_ => (int)tc.RawInteger(0,255)));
        else addr = Special(tc,V4);
        return new IPAddress(NetworkBytes(addr,4)).ToString();
    }

    internal static byte[] IPv6(TestCase tc) =>
        NetworkBytes(tc.RawInteger(0,1).IsZero ? Words(tc) : Special(tc,V6),16);

    internal static Guid Uuid(TestCase tc,int? version)
    {
        var bytes = NetworkBytes(Words(tc),16);
        if (version is int v)
        {
            bytes[6] = (byte)((bytes[6] & 15) | (v << 4));
            bytes[8] = (byte)((bytes[8] & 63) | 128);
        }
        else if (bytes.All(x => x == 0)) bytes[15] = 1;
        return new Guid(bytes,bigEndian:true);
    }
}
