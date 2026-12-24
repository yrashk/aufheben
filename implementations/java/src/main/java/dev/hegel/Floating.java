package dev.hegel;

import static java.lang.Double.*;

/** Float choices are binary64, including the pre-rounding value for a float draw. */
final class Floating {
    private static final long MASK = (1L<<52)-1;
    private final Stream rng;
    private final boolean narrow, nan, infinity;
    private final int exponent, precision;
    private final double low, high, normal, tiny, largest, minimum;

    Floating(Stream rng, int width, double low, double high, boolean nan, boolean infinity, double minimum) {
        this.rng = rng;
        this.nan = nan;
        this.infinity = infinity;
        this.low = low;
        this.high = high;
        this.minimum = minimum;
        narrow = width==32;
        exponent = narrow ? 127 : 1023;
        precision = narrow ? 23 : 52;
        normal = narrow ? Float.MIN_NORMAL : MIN_NORMAL;
        tiny = narrow ? Float.MIN_VALUE : MIN_VALUE;
        largest = narrow ? Float.MAX_VALUE : MAX_VALUE;
    }

    private long bits(double x) {
        return narrow ? Integer.toUnsignedLong(Float.floatToRawIntBits((float)x)) : doubleToRawLongBits(x);
    }

    private double real(long n) {
        return narrow ? Float.intBitsToFloat((int)n) : longBitsToDouble(n);
    }

    boolean valid(double x) {
        if (isNaN(x)) return nan;
        if (isInfinite(x) && !infinity) return false;
        return compare(low,x)<=0 && compare(x,high)<=0 && (x==0 || Math.abs(x)>=minimum);
    }

    double result(double x) {
        if (!narrow || !isFinite(x)) return x;
        if (Float.isFinite((float)x)) return (float)x;
        double a = Math.max(low,-largest), b = Math.min(high,largest);
        double mapped = a+(b-a)*((double)(doubleToRawLongBits(x)&MASK)/MASK);
        if (mapped != 0 && Math.abs(mapped) < minimum)
            mapped = minimum > b ? -minimum : minimum;
        // Take the endpoint's sign even on equality with zero.
        if (mapped <= a) mapped = a;
        if (mapped >= b) mapped = b;
        return (float)mapped;
    }

    private static double simplestPositive(double a, double b) {
        if (Math.ceil(a)<=b) return Math.ceil(a);
        long l = doubleToRawLongBits(a), h = doubleToRawLongBits(b);
        while ((h&MASK)!=0 && (h&(h-1))>=l) h &= h-1;
        return longBitsToDouble(h);
    }

    double simplest() {
        if (low>0) return simplestPositive(Math.max(low,minimum),high);
        if (high<0) return -simplestPositive(Math.max(-high,minimum),-low);
        return high==0 ? high : 0.0;
    }

    private boolean flip() { return rng.word()<0; }

    private long between(long a, long b) {
        long size = b-a+1, word = rng.word(), rem = word*size;
        long value = a+Math.unsignedMultiplyHigh(word,size);
        if (Long.compareUnsigned(rem,-size)>0 &&
            Long.compareUnsigned(rem+Math.unsignedMultiplyHigh(rng.word(),size),rem)<0) value++;
        return value;
    }

    private Double pick(double... values) {
        int count = 0;
        outer: for (double x : values) {
            if (!valid(x)) continue;
            for (int i=0; i<count; i++)
                if (doubleToRawLongBits(values[i])==doubleToRawLongBits(x)) continue outer;
            values[count++] = x;
        }
        return count==0 ? null : values[rng.index(count)];
    }

    private interface Magnitude { Double draw(double a, double b); }

    private Double signed(Magnitude sampler) {
        boolean negative = flip();
        for (int i=0; i<2; i++, negative=!negative) {
            double a = Math.max(minimum,negative ? -high : low);
            double b = Math.min(MAX_VALUE,negative ? -low : high);
            if (a<=b) {
                Double v = sampler.draw(a,b);
                if (v!=null) return negative ? -v : v;
            }
        }
        return null;
    }

    private Double band(double start, double end) {
        return signed((a,b) -> {
            long l = doubleToRawLongBits(Math.max(start,a)), h = doubleToRawLongBits(Math.min(end,b));
            if (l>h) return null;
            long base = between(l>>>52,h>>>52)<<52;
            return longBitsToDouble(between(Math.max(base,l),Math.min(base+MASK,h)));
        });
    }

    private Double integer(boolean half) {
        return signed((a,b) -> {
            double shift = half ? .5 : 0;
            long l = Math.max(half ? 0 : 1,(long)Math.ceil(a-shift));
            long h = Math.min(half ? (1L<<precision)-1 : 1L<<(precision+1),(long)Math.floor(b-shift));
            if (l>h) return null;
            int zeros = Long.numberOfLeadingZeros(l);
            int k = 64-zeros+rng.index(zeros-Long.numberOfLeadingZeros(h)+1);
            long power = 1L<<k;
            return between(Math.max(l,power>>>1),Math.min(h,power-1))+shift;
        });
    }

    private Double edge(boolean nearOne) {
        return signed((a,b) -> {
            long l = bits(a), h = bits(Math.min(b,largest));
            if (nearOne) {
                long one = bits(1), span = 1L<<(precision-1-rng.index(precision));
                boolean below = flip();
                for (int i=0; i<2; i++, below=!below) {
                    long x = Math.max(l,below ? one-2*span+1 : one);
                    long y = Math.min(h,below ? one-1 : one+span-1);
                    if (x<=y) return real(between(x,y));
                }
            } else {
                long first = Math.max(1,(l+(1L<<precision)-1)>>>precision), last = h>>>precision;
                if (first<=last) {
                    long v = between(first,last)<<precision;
                    return real(flip() && v>l ? v-1 : v);
                }
            }
            return null;
        });
    }

    private Double fraction() {
        boolean decimal = flip();
        long q = decimal ? (long)Math.pow(10,1+rng.index(8)) : 2*between(1,500)+1;
        long n = between(1,decimal ? 100*q : 300);
        if (n%(decimal ? 5 : q)==0) n++;
        double x = (flip() ? -n : n)/(double)q;
        if (valid(x)) return x;
        if (valid(-x)) return -x;
        if (!isFinite(high-low)) return null;
        long d = 2*between(1,500)+1;
        return low+(high-low)*(between(1,d-1)/(double)d);
    }

    private double successor(double x) {
        if (!narrow && doubleToRawLongBits(x)==Long.MIN_VALUE) return 0;
        if (x==0) return tiny;
        return real(bits(x)+(x<0 ? -1 : 1));
    }

    private Double category(int i) {
        return switch (i) {
            case 0 -> pick(low,high,successor(low),low+1,high-1,-successor(-high));
            case 1 -> band(normal,Math.nextDown(.1));
            case 2 -> band(tiny,normal-tiny);
            case 3 -> edge(true);
            case 4,5 -> integer(i==5);
            case 6 -> band(Math.scalb(1.,exponent),largest);
            case 7,8 -> {
                int k = (1+(i==7 ? exponent : -exponent))/2;
                yield band(Math.scalb(1.,k-(i==7 ? 1 : 2)),Math.nextDown(Math.scalb(1.,k+1)));
            }
            case 9 -> {
                if (!nan) yield null;
                long sign = flip() ? Long.MIN_VALUE : 0;
                long payload = flip() ? 1L<<51 : between(1,MASK);
                yield longBitsToDouble(sign|0x7ff0000000000000L|payload);
            }
            case 10 -> pick(POSITIVE_INFINITY,NEGATIVE_INFINITY);
            case 11 -> pick(largest,-largest);
            case 12 -> pick(1L<<(precision+1),-(1L<<(precision+1)));
            case 13 -> pick(0.,-0.);
            case 14 -> edge(false);
            case 15 -> fraction();
            default -> null;
        };
    }

    double sample() {
        double u = rng.unit(), sum = 0;
        for (int i=0; i<rng.floatWeights.length; i++) {
            sum += rng.floatWeights[i];
            if (u<sum) {
                Double x = category(i);
                if (x!=null && valid(x)) return x;
                break;
            }
        }
        if (flip()) {
            Double x = band(minimum,MAX_VALUE);
            if (x!=null) return x;
        }
        double t = rng.unit();
        double x = Math.max(low,-MAX_VALUE)*(1-t)+Math.min(high,MAX_VALUE)*t;
        return valid(x) ? x : simplest();
    }
}
