package dev.hegel;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.util.*;
import static java.math.BigInteger.*;

/** Inclusive integer sampling, including the separate arbitrary-width distribution. */
final class Integers {
    private static final NavigableSet<BigInteger> special = new TreeSet<>(), diffuse = new TreeSet<>();
    private static final BigInteger TWO128 = ONE.shiftLeft(128);
    static {
        for (int i=-8; i<=8; i++) special.add(valueOf(i));
        for (int i=4; i<=13; i++) {
            BigInteger x = ONE.shiftLeft(i);
            Collections.addAll(special, x, x.subtract(ONE), x.negate(), ONE.subtract(x));
        }
        for (int i : new int[]{15,31,63}) {
            BigInteger x = ONE.shiftLeft(i);
            Collections.addAll(special, x.negate(), x.subtract(ONE));
        }
        for (int i=16; i<=65; i++) nearby(ONE.shiftLeft(i));
        for (int i=5; i<=19; i++) nearby(TEN.pow(i));
        BigInteger f = ONE;
        for (int i=1; i<=20; i++) {
            f = f.multiply(valueOf(i));
            if (i>=9) nearby(f);
        }
        for (String s : List.of("510510","6469693230","304250263527210","32589158477190044730"))
            nearby(new BigInteger(s));
    }

    private static void nearby(BigInteger n) {
        for (int i=-1; i<=1; i++) {
            BigInteger x = n.add(valueOf(i));
            Collections.addAll(diffuse, x, x.negate());
        }
    }

    private static BigInteger pick(Stream s, Collection<BigInteger> pool) {
        long n = pool.size(), product = n * (s.word() >>> 32);
        if ((product & 0xffffffffL) > (1L<<32)-n)
            product += (n * (s.word() >>> 32)) >>> 32;
        return pool.toArray(BigInteger[]::new)[(int)(product >>> 32)];
    }

    private static BigInteger unsigned(long x) {
        return valueOf(x >>> 1).shiftLeft(1).add(valueOf(x & 1));
    }

    private static BigInteger product(Stream s, BigInteger n) {
        BigInteger low = unsigned(s.word());
        return unsigned(s.word()).shiftLeft(64).add(low).multiply(n);
    }

    static BigInteger draw(Stream s, BigInteger lo, BigInteger hi) {
        if (lo.equals(hi)) return lo;
        BigInteger span = hi.subtract(lo);
        boolean big = lo.bitLength()>127 || hi.bitLength()>127;
        double u = s.unit();
        var a = special.subSet(lo,true,hi,true);
        var b = diffuse.subSet(lo,true,hi,true);
        if (!big && span.bitLength()<=8) {
            var pool = new TreeSet<>(a);
            pool.addAll(b);
            Collections.addAll(pool,lo,hi);
            if (u < Math.min(.5, .01*pool.size())) return pick(s,pool);
        } else {
            double threshold = s.weights[0];
            if (u < threshold)
                return pick(s,new LinkedHashSet<>(List.of(lo,hi,lo.add(ONE),hi.subtract(ONE))));
            threshold += s.weights[1];
            if (u < threshold && !a.isEmpty()) return pick(s,a);
            if (u < threshold + s.weights[2]) {
                if (big) {
                    var powers = new TreeSet<BigInteger>();
                    for (int i=1; i<=Math.min(128,span.bitLength()); i++) {
                        BigInteger x = ONE.shiftLeft(i);
                        Collections.addAll(powers,x,x.negate());
                    }
                    b = powers.subSet(lo,true,hi,true);
                }
                if (!b.isEmpty()) return pick(s,b);
            }
        }
        if (big) return large(s,lo,hi);
        double lower = cdf(lo.doubleValue()-.5), upper = cdf(hi.doubleValue()+.5);
        if (upper-lower < 1e-13) {
            BigInteger n = span.add(ONE), p = product(s,n);
            if (p.mod(TWO128).compareTo(TWO128.subtract(n))>0)
                p = p.add(product(s,n).shiftRight(128));
            return lo.add(p.shiftRight(128));
        }
        return sample(lower,upper,s).max(lo).min(hi);
    }

    private static BigInteger large(Stream s, BigInteger lo, BigInteger hi) {
        BigInteger center = ZERO.max(lo).min(hi);
        BigInteger left = center.subtract(lo), right = hi.subtract(center), span = left.max(right);
        double max = Math.min(Double.MAX_VALUE,span.doubleValue());
        int width = Math.min(span.bitLength(),sample(cdf(-.5),cdf(max+.5),s).bitLength());
        BigInteger n = ZERO;
        if (width>0) {
            BigInteger floor = ONE.shiftLeft(width-1);
            BigInteger room = floor.subtract(ONE).min(span.subtract(floor));
            int bits = room.bitLength();
            BigInteger mask = ONE.shiftLeft(bits).subtract(ONE);
            do {
                n = ZERO;
                for (int i=0; i<bits; i+=8)
                    n = n.or(valueOf((s.word() >>> 32)&255).shiftLeft(i));
                n = n.and(mask);
            } while (n.compareTo(room)>0);
            n = n.add(floor);
        }
        if (n.compareTo(left)<=0 && (n.compareTo(right)>0 || s.word()<0)) return center.subtract(n);
        return center.add(n);
    }

    // Normalization at the joins of the linear core and the two logarithmic tails.
    private static final double RIGHT=.6996197804195076, ALPHA=1.5128493557095921,
        BETA=.09113995667949251, EDGE=.4544300216602538, LN2=Math.log(2);

    private static double cdf(double x) {
        if (Math.abs(x)<=256) return EDGE + BETA*((x+256)/512);
        // Extract the binary exponent first so powers of two map to exact integers.
        double v = 1+Math.abs(x);
        int exponent = Math.getExponent(v);
        double z = (exponent + Math.log(Math.scalb(v,-exponent))/LN2)/13;
        double outer = .5 + Math.copySign(.5,x)*(z/Math.sqrt(2+z*z));
        return x<0 ? ALPHA*outer : EDGE+BETA+ALPHA*(outer-RIGHT);
    }

    private static BigInteger sample(double a, double b, Stream s) {
        double u = a+s.unit()*(b-a), x;
        if (EDGE<u && u<EDGE+BETA) x = -256+512*((u-EDGE)/BETA);
        else {
            double p = u<=EDGE ? u/ALPHA : RIGHT+(u-EDGE-BETA)/ALPHA;
            double y = 13*((2*p-1)/Math.sqrt(2*p*(1-p)));
            x = Math.copySign(Math.expm1(Math.abs(y)*LN2),y);
        }
        // Preserve the exact binary value even outside the signed long range.
        if (Math.abs(x)>=0x1p63) return new BigDecimal(x).toBigInteger();
        long n = (long)x;
        if (Math.abs(x-n)>=.5) n += x>0 ? 1 : -1;
        return valueOf(n);
    }
}
