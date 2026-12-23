package dev.hegel;

/** SplitMix64 seed expansion and xoshiro256++ case streams. */
final class Stream {
    private long a, b, c, d;
    final double[] weights = {.08, .8, .12, 2.2};
    final double[] floatWeights = new double[17];

    Stream(long seed) {
        long step = 0x9e3779b97f4a7c15L;
        a = mix(seed += step);
        b = mix(seed += step);
        c = mix(seed += step);
        d = mix(seed + step);
    }

    private static long mix(long z) {
        z = (z ^ z >>> 30) * 0xbf58476d1ce4e5b9L;
        z = (z ^ z >>> 27) * 0x94d049bb133111ebL;
        return z ^ z >>> 31;
    }

    private Stream(Stream parent) {
        a = parent.word();
        b = parent.word();
        c = parent.word();
        d = parent.word();
    }

    long word() {
        long result = a + Long.rotateLeft(a + d, 23);
        long t = b << 17;
        c ^= a;
        d ^= b;
        b ^= c;
        a ^= d;
        c ^= t;
        d = Long.rotateLeft(d, 45);
        return result;
    }

    int index(int n) {
        long product = n * (word() >>> 32);
        if ((product & 0xffffffffL) > (1L<<32)-n)
            product += (n * (word() >>> 32)) >>> 32;
        return (int)(product >>> 32);
    }

    double unit() { return (word() >>> 11) * 0x1p-53; }

    private double gamma(double shape) {
        if (shape < 1) return gamma(shape + 1) * Math.pow(unit(), 1 / shape);
        double offset = shape - 1.0 / 3, scale = 1 / Math.sqrt(9 * offset);
        while (true) {
            double x = Math.sqrt(-2 * Math.log(1 - unit())) * Math.cos(2 * Math.PI * unit());
            double t = 1 + scale * x;
            if (t <= 0) continue;
            double v = t * t * t, u = unit();
            if (u < 1 - .0331 * x * x * x * x ||
                Math.log(u) < .5 * x * x + offset * (1 - v + Math.log(v))) return offset * v;
        }
    }

    Stream branch() {
        var child = new Stream(this);
        System.arraycopy(weights,0,child.weights,0,weights.length);
        System.arraycopy(floatWeights,0,child.floatWeights,0,floatWeights.length);
        return child;
    }

    Stream spawn() {
        Stream child = new Stream(this);
        // Every fresh case first consumes the integer and float parameters.
        double total = 0;
        for (int i=0; i<4; i++) total += (child.weights[i] = child.gamma(child.weights[i]));
        for (int i=0; i<4; i++) child.weights[i] /= total;
        total = 0;
        for (int i=0; i<17; i++) {
            double shape = i==16 ? 4 : i>=9 && i<14 ? .125 : .25;
            total += (child.floatWeights[i] = child.gamma(shape));
        }
        for (int i=0; i<17; i++) child.floatWeights[i] /= total;
        return child;
    }

    boolean continueList(double p) {
        // Collection continuation samples the low byte, unlike a public Boolean.
        int threshold = Math.clamp((int)(256*(1-p)),1,255);
        return (word() & 255)>=threshold;
    }

    boolean coin(double p) {
        // The threshold is floor(p * 2^64). Java's signed cast saturates
        // at 2^63, so split there before comparing unsigned words.
        long threshold = p < .5 ? (long)(p * 0x1p64) : Long.MIN_VALUE + (long)((p-.5) * 0x1p64);
        return Long.compareUnsigned(word(), threshold) < 0;
    }
}
