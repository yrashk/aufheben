package dev.hegel;

import java.util.*;
import dev.hegel.TestCase.*;

/** Lazy, so spawning a case consumes root words between successful proposals. */
final class Mutations {
    private final List<List<Span>> groups = new ArrayList<>();
    private final List<Node> nodes;
    private final List<Object> values;
    private int remaining = 5;

    Mutations(TestCase tc, List<Object> values) {
        this.values = values;
        nodes = tc.choices;
        var byLabel = new LinkedHashMap<Long,Set<Span>>();
        for (Span s : tc.spans) {
            if (!s.discarded()) byLabel.computeIfAbsent(s.label(),k -> new LinkedHashSet<>()).add(s);
        }
        for (var spans : byLabel.values()) {
            if (spans.size()>1)
                groups.add(spans.stream().sorted(Comparator.comparingInt(Span::start)
                    .thenComparingInt(Span::end)).toList());
        }
    }

    static List<Object> values(TestCase tc) {
        return tc.choices.stream().map(n -> (Object)switch (n) {
            case Branch b -> new ChildValues(values(b.child()));
            case FloatChoice f -> Long.valueOf(f.bits());
            case TextChoice t -> t.value();
            case ByteChoice b -> b.data().duplicate();
            case IntegerChoice i -> i.value();
            case Choice b -> b.value();
        }).toList();
    }

    private static boolean compatible(Node a, Node b) {
        if (a instanceof FloatChoice x && b instanceof FloatChoice y)
            return x.width()==y.width() && Double.compare(x.low(),y.low())==0 &&
                Double.compare(x.high(),y.high())==0 && x.nan()==y.nan() &&
                x.infinity()==y.infinity() && x.minimum()==y.minimum();
        if (a instanceof TextChoice x && b instanceof TextChoice y)
            return x.min()==y.min() && x.max()==y.max() && x.intervals().equals(y.intervals());
        if (a instanceof ByteChoice x && b instanceof ByteChoice y)
            return x.min()==y.min() && x.max()==y.max();
        if (a instanceof IntegerChoice x && b instanceof IntegerChoice y)
            return x.lo().equals(y.lo()) && x.hi().equals(y.hi());
        return a instanceof Choice x && b instanceof Choice y && x.p()==y.p();
    }

    List<Object> next(Stream rng, Set<List<Object>> seen) {
        while (!groups.isEmpty() && remaining-- > 0) {
            var group = groups.get(rng.index(groups.size()));
            int i = rng.index(group.size()), j = rng.index(group.size()-1);
            if (j>=i) j++;
            Span left = group.get(Math.min(i,j)), right = group.get(Math.max(i,j));
            int a = left.start(), b = left.end(), c = right.start(), d = right.end();
            if (a==b || c==d || !compatible(nodes.get(a),nodes.get(c))) continue;
            var prefix = new ArrayList<Object>();
            if (d<=b) {
                prefix.addAll(values.subList(0,c));
                prefix.addAll(values.subList(a,values.size()));
            } else {
                if (b>c) continue;
                var source = rng.word()<0 ? values.subList(a,b) : values.subList(c,d);
                prefix.addAll(values.subList(0,a));
                prefix.addAll(source);
                prefix.addAll(values.subList(b,c));
                prefix.addAll(source);
                prefix.addAll(values.subList(d,values.size()));
            }
            if (!seen.contains(prefix)) return prefix;
        }
        return null;
    }
}
