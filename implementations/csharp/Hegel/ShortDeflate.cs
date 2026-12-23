namespace Hegel;

// Single-block V1 writer following miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951.
internal sealed class ShortDeflate {
    private static readonly int[] lengths = {3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131};
    private static readonly int[] distances = {1,2,3,4,5,7,9,13,17,25,33,49,65,97,129};
    private static readonly int[] order = {16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15};
    private readonly record struct Token(int symbol, int value, int extra) {}
    private record Tree(int weight, int serial, Tree? left, Tree? right) {}

    private static void depths(Tree root, int[] sizes, int depth) {
        if (root.left == null) sizes[root.serial] = Math.Max(1,depth);
        else {
            depths(root.left,sizes,depth+1);
            depths(root.right!,sizes,depth+1);
        }
    }

    private static int[] widths(int[] counts, int minimum) {
        // Equal weights use symbol order and then creation order.
        var queue = new PriorityQueue<Tree,(int Weight,int Serial)>();
        int serial = counts.Length;
        for (int i=0; i<counts.Length; i++) if (counts[i]>0) {
            queue.Enqueue(new Tree(counts[i],i,null,null),(counts[i],i));
            minimum = Math.Max(minimum,i+1);
        }
        while (queue.Count>1) {
            var a = queue.Dequeue();
            var b = queue.Dequeue();
            queue.Enqueue(new Tree(a.weight+b.weight,serial,a,b),(a.weight+b.weight,serial++));
        }
        int[] sizes = new int[minimum];
        if (queue.Count>0) depths(queue.Dequeue(),sizes,0);
        return sizes;
    }

    private static int[] codes(int[] sizes) {
        int[] result = new int[sizes.Length];
        int next = 0;
        for (int w=1; w<=15; w++) {
            next <<= 1;
            for (int i=0; i<sizes.Length; i++) if (sizes[i]==w) {
                for (int j=0; j<w; j++) result[i] = 2*result[i]+((next>>j)&1);
                next++;
            }
        }
        return result;
    }

    private static List<Token> runs(int[] sizes) {
        var result = new List<Token>();
        for (int i=0; i<sizes.Length;) {
            int w=sizes[i], start=i;
            while (i<sizes.Length && sizes[i]==w) i++;
            int n=i-start;
            if (w>0) { result.Add(new Token(w,0,0)); n--; }
            while (n>=3) {
                int k=Math.Min(n,w>0 ? 6 : 138);
                if (w>0) result.Add(new Token(16,k-3,2));
                else if (k<=10) result.Add(new Token(17,k-3,3));
                else result.Add(new Token(18,k-11,7));
                n-=k;
            }
            while (n-->0) result.Add(new Token(w,0,0));
        }
        return result;
    }

    private static int slot(int[] table,int x) {
        int i=table.Length-1;
        while (table[i]>x) i--;
        return i;
    }

    private readonly MemoryStream output = new();
    private int pending,used;
    private void emit(int x,int width) {
        pending |= x<<used;
        used+=width;
        while (used>=8) {
            output.WriteByte((byte)(pending&255));
            pending>>=8;
            used-=8;
        }
    }

    private bool header(int[] lit,int[] dist) {
        int[] both = new int[lit.Length+dist.Length];
        Array.Copy(lit,0,both,0,lit.Length);
        Array.Copy(dist,0,both,lit.Length,dist.Length);
        var packed=runs(both);
        int[] counts=new int[19];
        foreach (var t in packed) counts[t.symbol]++;
        int[] sizes=widths(counts,19);
        foreach (int v in sizes) if (v>7) return false;
        int[] table=codes(sizes);
        int n=4;
        for (int j=4; j<19; j++) if (sizes[order[j]]>0) n=j+1;
        emit(5,3);
        emit(lit.Length-257,5);
        emit(dist.Length-1,5);
        emit(n-4,4);
        for (int i=0; i<n; i++) emit(sizes[order[i]],3);
        foreach (var t in packed) {
            emit(table[t.symbol],sizes[t.symbol]);
            emit(t.value,t.extra);
        }
        return true;
    }

    // raw[0] is the envelope tag. Offset zero of the body is the empty chain.
    internal static byte[]? Pack(byte[] raw) {
        if (raw.Length>148) return null;
        return new ShortDeflate().encode(raw);
    }

    private byte[]? encode(byte[] raw) {
        int[] best=new int[raw.Length+1], back=new int[raw.Length];
        for (int i=1; i<raw.Length; i++) {
            best[i]=2;
            for (int j=i-1; j>1; j--) {
                int k=0;
                while (i+k<raw.Length && raw[i+k]==raw[j+k]) k++;
                if (k>best[i]) { best[i]=k; back[i]=i-j; }
            }
        }
        var items=new List<Token>();
        for (int i=1; i<raw.Length;) {
            if (back[i]==0 || best[i+1]>best[i]) items.Add(new Token(raw[i++]&255,0,0));
            else {
                items.Add(new Token(257+slot(lengths,best[i]),best[i],back[i]));
                i+=best[i];
            }
        }
        items.Add(new Token(256,0,0));
        output.WriteByte((byte)(1));
        output.WriteByte((byte)(120));
        output.WriteByte((byte)(156));
        int[] lit=new int[288], dist=new int[32];
        if (raw.Length-1<48) {
            emit(3,3);
            for (int i=0; i<288; i++) lit[i]=i<144 ? 8 : i<256 ? 9 : i<280 ? 7 : 8;
            for (int i=0; i<32; i++) dist[i]=5;
        } else {
            foreach (var t in items) {
                lit[t.symbol]++;
                if (t.extra>0) dist[slot(distances,t.extra)]++;
            }
            lit=widths(lit,257);
            dist=widths(dist,1);
            if (!header(lit,dist)) return null;
        }
        int[] literals=codes(lit), offsets=codes(dist);
        foreach (var t in items) {
            emit(literals[t.symbol],lit[t.symbol]);
            if (t.extra==0) continue;
            int j=t.symbol-257;
            emit(t.value-lengths[j],Math.Max(0,j/4-1));
            j=slot(distances,t.extra);
            emit(offsets[j],dist[j]);
            emit(t.extra-distances[j],Math.Max(0,j/2-1));
        }
        if (used>0) output.WriteByte((byte)(pending));
        int a=1,b=0;
        for (int i=1; i<raw.Length; i++) {
            a=(a+(raw[i]&255))%65521;
            b=(b+a)%65521;
        }
        output.WriteByte((byte)(b>>8));
        output.WriteByte((byte)(b&255));
        output.WriteByte((byte)(a>>8));
        output.WriteByte((byte)(a&255));
        byte[] packed=output.ToArray();
        return packed.Length<raw.Length ? packed : raw;
    }
}
