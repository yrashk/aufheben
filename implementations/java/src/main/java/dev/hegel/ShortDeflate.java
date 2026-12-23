package dev.hegel;

import java.io.ByteArrayOutputStream;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.PriorityQueue;

// Single-block V1 writer following miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951.
final class ShortDeflate {
    private static final int[] lengths = {3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258};
    private static final int[] distances = {1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145};
    private static final int[] order = {16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15};
    private record Token(int symbol, int value, int extra) {}
    private record Tree(int weight, int serial, Tree left, Tree right) {}

    private static void depths(Tree root, int[] sizes, int depth) {
        if (root.left == null) sizes[root.serial] = Math.max(1,depth);
        else {
            depths(root.left,sizes,depth+1);
            depths(root.right,sizes,depth+1);
        }
    }

    private static int[] widths(int[] counts, int minimum, int limit) {
        // Equal weights use symbol order and then creation order.
        var queue = new PriorityQueue<Tree>(Comparator.comparingInt(Tree::weight).thenComparingInt(Tree::serial));
        int serial = counts.length;
        for (int i=0; i<counts.length; i++) if (counts[i]>0) {
            queue.add(new Tree(counts[i],i,null,null));
            minimum = Math.max(minimum,i+1);
        }
        while (queue.size()>1) {
            var a = queue.remove();
            var b = queue.remove();
            queue.add(new Tree(a.weight+b.weight,serial++,a,b));
        }
        int[] sizes = new int[minimum];
        if (queue.size()>0) depths(queue.remove(),sizes,0);
        for (int w : sizes) if (w>limit) {
            limitWidths(counts, sizes, limit);
            break;
        }
        return sizes;
    }

    private static void limitWidths(int[] counts, int[] sizes, int limit) {
        // Count deepest-level slots after clamping. Each split leaves room
        // to retire one excess slot without changing the number of symbols.
        int[] histogram = new int[limit+1];
        var symbols = new ArrayList<Integer>();
        int occupied = 0;
        for (int i=0; i<sizes.length; i++) if (sizes[i]>0) {
            int w = Math.min(limit,sizes[i]);
            histogram[w]++;
            occupied += 1 << (limit-w);
            symbols.add(i);
        }
        for (; occupied>(1<<limit); occupied--) {
            int w = limit-1;
            while (histogram[w]==0) w--;
            histogram[limit]--;
            histogram[w]--;
            histogram[w+1]+=2;
        }
        // miniz_oxide assigns shorter widths to higher symbols on a tie.
        symbols.sort(Comparator.<Integer>comparingInt(i -> counts[i]).thenComparingInt(i -> i));
        for (int w=1; w<=limit; w++)
            for (int n=0; n<histogram[w]; n++) sizes[symbols.removeLast()] = w;
    }

    private static int[] codes(int[] sizes) {
        int[] result = new int[sizes.length];
        int next = 0;
        for (int w=1; w<=15; w++) {
            next <<= 1;
            for (int i=0; i<sizes.length; i++) if (sizes[i]==w) {
                for (int j=0; j<w; j++) result[i] = 2*result[i]+((next>>j)&1);
                next++;
            }
        }
        return result;
    }

    private static ArrayList<Token> runs(int[] sizes) {
        var result = new ArrayList<Token>();
        for (int i=0; i<sizes.length;) {
            int w=sizes[i], start=i;
            while (i<sizes.length && sizes[i]==w) i++;
            int n=i-start;
            if (w>0) { result.add(new Token(w,0,0)); n--; }
            while (n>=3) {
                int k=Math.min(n,w>0 ? 6 : 138);
                if (w>0) result.add(new Token(16,k-3,2));
                else if (k<=10) result.add(new Token(17,k-3,3));
                else result.add(new Token(18,k-11,7));
                n-=k;
            }
            while (n-->0) result.add(new Token(w,0,0));
        }
        return result;
    }

    private static int slot(int[] table,int x) {
        int i=table.length-1;
        while (table[i]>x) i--;
        return i;
    }

    private final ByteArrayOutputStream out = new ByteArrayOutputStream();
    private int pending,used;
    private void emit(int x,int width) {
        pending |= x<<used;
        used+=width;
        while (used>=8) {
            out.write(pending&255);
            pending>>=8;
            used-=8;
        }
    }

    private void header(int[] lit,int[] dist) {
        int[] both = new int[lit.length+dist.length];
        System.arraycopy(lit,0,both,0,lit.length);
        System.arraycopy(dist,0,both,lit.length,dist.length);
        var packed=runs(both);
        int[] counts=new int[19];
        for (var t : packed) counts[t.symbol]++;
        int[] sizes=widths(counts,19,7);
        int[] table=codes(sizes);
        int n=4;
        for (int j=4; j<19; j++) if (sizes[order[j]]>0) n=j+1;
        emit(5,3);
        emit(lit.length-257,5);
        emit(dist.length-1,5);
        emit(n-4,4);
        for (int i=0; i<n; i++) emit(sizes[order[i]],3);
        for (var t : packed) {
            emit(table[t.symbol],sizes[t.symbol]);
            emit(t.value,t.extra);
        }
    }

    // raw[0] is the envelope tag. Offset zero of the body is the empty chain.
    static byte[] pack(byte[] raw) {
        if (raw.length - 1 > 8192) return null;
        return new ShortDeflate().encode(raw);
    }

    private record Match(int length, int distance) {}

    // Level six searches in groups of three. A matching two-byte suffix
    // consumes the rest of that group, even when the match is shorter.
    private static Match match(byte[] raw, int[] prior, int i, int length) {
        int limit=Math.min(258,raw.length-i), distance=0, j=i;
        for (int groups=length<32 ? 43 : 11; groups>0 && length<limit; groups--) {
            for (int probe=0; probe<3; probe++) {
                j=prior[j];
                if (j==0) return new Match(length,distance);
                if (raw[i+length-1]!=raw[j+length-1] || raw[i+length]!=raw[j+length]) continue;
                int k=0;
                while (k<limit && raw[i+k]==raw[j+k]) k++;
                if (k>length) { length=k; distance=i-j; }
                break;
            }
        }
        return new Match(length,distance);
    }

    private byte[] encode(byte[] raw) {
        int[] prior=new int[raw.length];
        var heads=new HashMap<Integer,Integer>();
        for (int i=2; i+2<raw.length; i++) {
            int key=((raw[i]&255)<<10 ^ (raw[i+1]&255)<<5 ^ (raw[i+2]&255)) & 32767;
            var previous=heads.put(key,i);
            if (previous!=null) prior[i]=previous;
        }
        var items=new ArrayList<Token>();
        for (int i=1; i<raw.length;) {
            var best=match(raw,prior,i,2);
            while (best.distance!=0 && best.length<128) {
                var longer=match(raw,prior,i+1,best.length);
                if (longer.distance==0) break;
                items.add(new Token(raw[i++]&255,0,0));
                best=longer;
            }
            if (best.distance==0) items.add(new Token(raw[i++]&255,0,0));
            else {
                items.add(new Token(257+slot(lengths,best.length),best.length,best.distance));
                i+=best.length;
            }
        }
        items.add(new Token(256,0,0));
        out.write(1);
        out.write(120);
        out.write(156);
        int[] lit=new int[288], dist=new int[32];
        if (raw.length-1<48) {
            emit(3,3);
            for (int i=0; i<288; i++) lit[i]=i<144 ? 8 : i<256 ? 9 : i<280 ? 7 : 8;
            for (int i=0; i<32; i++) dist[i]=5;
        } else {
            for (var t : items) {
                lit[t.symbol]++;
                if (t.extra>0) dist[slot(distances,t.extra)]++;
            }
            lit=widths(lit,257,15);
            dist=widths(dist,1,15);
            header(lit,dist);
        }
        int[] literals=codes(lit), offsets=codes(dist);
        for (var t : items) {
            emit(literals[t.symbol],lit[t.symbol]);
            if (t.extra==0) continue;
            int j=t.symbol-257;
            emit(t.value-lengths[j],j==28 ? 0 : Math.max(0,j/4-1));
            j=slot(distances,t.extra);
            emit(offsets[j],dist[j]);
            emit(t.extra-distances[j],Math.max(0,j/2-1));
        }
        if (used>0) out.write(pending);
        int a=1,b=0;
        for (int i=1; i<raw.length; i++) {
            a=(a+(raw[i]&255))%65521;
            b=(b+a)%65521;
        }
        out.write(b>>8);
        out.write(b&255);
        out.write(a>>8);
        out.write(a&255);
        byte[] packed=out.toByteArray();
        return packed.length<raw.length ? packed : raw;
    }
}
