package dev.hegel;

import java.util.*;

/** Ordered Unicode scalar intervals used by the text generator. */
public final class TextDomain {
    // Hegel GLOBAL_CONSTANTS_STRINGS, in sampling order (LICENSE.hegel).
    private static final String[] EXAMPLES = {
        "undefined",
        "null",
        "NULL",
        "nil",
        "NIL",
        "true",
        "false",
        "True",
        "False",
        "TRUE",
        "FALSE",
        "None",
        "none",
        "if",
        "then",
        "else",
        "__dict__",
        "__proto__",
        "0",
        "1e100",
        "0..0",
        "0/0",
        "1/0",
        "+0.0",
        "Infinity",
        "-Infinity",
        "Inf",
        "INF",
        "NaN",
        "999999999999999999999999999999",
        ",./;'[]\\-=<>?:\"{}|_+!@#$%^&*()`~",
        "\u03a9\u2248\u00e7\u221a\u222b\u02dc\u00b5\u2264\u2265\u00f7\u00e5\u00df\u2202\u0192\u00a9\u02d9\u2206\u02da\u00ac\u2026\u00e6\u0153\u2211\u00b4\u00ae\u2020\u00a5\u00a8\u02c6\u00f8\u03c0\u201c\u2018\u00a1\u2122\u00a3\u00a2\u221e\u00a7\u00b6\u2022\u00aa\u00ba\u2013\u2260\u00b8\u02db\u00c7\u25ca\u0131\u02dc\u00c2\u00af\u02d8\u00bf\u00c5\u00cd\u00ce\u00cf\u02dd\u00d3\u00d4\u00d2\u00da\u00c6\u2603\u0152\u201e\u00b4\u2030\u02c7\u00c1\u00a8\u02c6\u00d8\u220f\u201d\u2019`\u2044\u20ac\u2039\u203a\ufb01\ufb02\u2021\u00b0\u00b7\u201a\u2014\u00b1",
        "\u023a",
        "\u023e",
        "\u00e6\u0153\u00c6\u0152\ufb00\u02a4\u02a8\u00df",
        "(\u256f\u00b0\u25a1\u00b0\uff09\u256f\ufe35 \u253b\u2501\u253b)",
        "\ud83d\ude0d",
        "\ud83c\uddfa\ud83c\uddf8",
        "\ud83c\udffb",
        "\ud83d\udc4d\ud83c\udffb",
        "\u0627\u0644\u0643\u0644 \u0641\u064a \u0627\u0644\u0645\u062c\u0645\u0648 \u0639\u0629",
        "\u169b\u1684\u1693\u1690\u168b\u1692\u1684 \u1691\u1684\u1682\u1691\u168f\u1685\u169c",
        "\u0e01\u0e32",
        "\u0e01 \u0e33\u0e01\u0e33",
        "\ud835\udc13\ud835\udc21\ud835\udc1e \ud835\udc2a\ud835\udc2e\ud835\udc22\ud835\udc1c\ud835\udc24 \ud835\udc1b\ud835\udc2b\ud835\udc28\ud835\udc30\ud835\udc27 \ud835\udc1f\ud835\udc28\ud835\udc31 \ud835\udc23\ud835\udc2e\ud835\udc26\ud835\udc29\ud835\udc2c \ud835\udc28\ud835\udc2f\ud835\udc1e\ud835\udc2b \ud835\udc2d\ud835\udc21\ud835\udc1e \ud835\udc25\ud835\udc1a\ud835\udc33\ud835\udc32 \ud835\udc1d\ud835\udc28\ud835\udc20",
        "\ud835\udd7f\ud835\udd8d\ud835\udd8a \ud835\udd96\ud835\udd9a\ud835\udd8e\ud835\udd88\ud835\udd90 \ud835\udd87\ud835\udd97\ud835\udd94\ud835\udd9c\ud835\udd93 \ud835\udd8b\ud835\udd94\ud835\udd9d \ud835\udd8f\ud835\udd9a\ud835\udd92\ud835\udd95\ud835\udd98 \ud835\udd94\ud835\udd9b\ud835\udd8a\ud835\udd97 \ud835\udd99\ud835\udd8d\ud835\udd8a \ud835\udd91\ud835\udd86\ud835\udd9f\ud835\udd9e \ud835\udd89\ud835\udd94\ud835\udd8c",
        "\ud835\udc7b\ud835\udc89\ud835\udc86 \ud835\udc92\ud835\udc96\ud835\udc8a\ud835\udc84\ud835\udc8c \ud835\udc83\ud835\udc93\ud835\udc90\ud835\udc98\ud835\udc8f \ud835\udc87\ud835\udc90\ud835\udc99 \ud835\udc8b\ud835\udc96\ud835\udc8e\ud835\udc91\ud835\udc94 \ud835\udc90\ud835\udc97\ud835\udc86\ud835\udc93 \ud835\udc95\ud835\udc89\ud835\udc86 \ud835\udc8d\ud835\udc82\ud835\udc9b\ud835\udc9a \ud835\udc85\ud835\udc90\ud835\udc88",
        "\ud835\udce3\ud835\udcf1\ud835\udcee \ud835\udcfa\ud835\udcfe\ud835\udcf2\ud835\udcec\ud835\udcf4 \ud835\udceb\ud835\udcfb\ud835\udcf8\ud835\udd00\ud835\udcf7 \ud835\udcef\ud835\udcf8\ud835\udd01 \ud835\udcf3\ud835\udcfe\ud835\udcf6\ud835\udcf9\ud835\udcfc \ud835\udcf8\ud835\udcff\ud835\udcee\ud835\udcfb \ud835\udcfd\ud835\udcf1\ud835\udcee \ud835\udcf5\ud835\udcea\ud835\udd03\ud835\udd02 \ud835\udced\ud835\udcf8\ud835\udcf0",
        "\ud835\udd4b\ud835\udd59\ud835\udd56 \ud835\udd62\ud835\udd66\ud835\udd5a\ud835\udd54\ud835\udd5c \ud835\udd53\ud835\udd63\ud835\udd60\ud835\udd68\ud835\udd5f \ud835\udd57\ud835\udd60\ud835\udd69 \ud835\udd5b\ud835\udd66\ud835\udd5e\ud835\udd61\ud835\udd64 \ud835\udd60\ud835\udd67\ud835\udd56\ud835\udd63 \ud835\udd65\ud835\udd59\ud835\udd56 \ud835\udd5d\ud835\udd52\ud835\udd6b\ud835\udd6a \ud835\udd55\ud835\udd60\ud835\udd58",
        "\u0287\u01dd\u026f\u0250 \u0287\u1d09s \u0279olop \u026fnsd\u1d09 \u026f\u01dd\u0279o\u02e5",
        "NUL",
        "COM1",
        "LPT1",
        "Scunthorpe",
        "\u1e70\u033a\u033a\u0315o\u035e \u0337i\u0332\u032c\u0347\u032a\u0359n\u031d\u0317\u0355v\u031f\u031c\u0318\u0326\u035fo\u0336\u0319\u0330\u0320k\u00e8\u035a\u032e\u033a\u032a\u0339\u0331\u0324 \u0316t\u031d\u0355\u0333\u0323\u033b\u032a\u035eh\u033c\u0353\u0332\u0326\u0333\u0318\u0332e\u0347\u0323\u0330\u0326\u032c\u034e \u0322\u033c\u033b\u0331\u0318h\u035a\u034e\u0359\u031c\u0323\u0332\u0345i\u0326\u0332\u0323\u0330\u0324v\u033b\u034de\u033a\u032d\u0333\u032a\u0330-m\u0322i\u0345n\u0316\u033a\u031e\u0332\u032f\u0330d\u0335\u033c\u031f\u0359\u0329\u033c\u0318\u0333 \u031e\u0325\u0331\u0333\u032dr\u031b\u0317\u0318e\u0359p\u0360r\u033c\u031e\u033b\u032d\u0317e\u033a\u0320\u0323\u035fs\u0318\u0347\u0333\u034d\u031d\u0349e\u0349\u0325\u032f\u031e\u0332\u035a\u032c\u035c\u01f9\u032c\u034e\u034e\u031f\u0316\u0347\u0324t\u034d\u032c\u0324\u0353\u033c\u032d\u0358\u0345i\u032a\u0331n\u0360g\u0334\u0349 \u034f\u0349\u0345c\u032c\u031fh\u0361a\u032b\u033b\u032f\u0358o\u032b\u031f\u0316\u034d\u0319\u031d\u0349s\u0317\u0326\u0332.\u0328\u0339\u0348\u0323",
        "\u092e\u0928\u0940\u0937 \u0645\u0646\u0634",
        "\u092a\u0928\u094d\u0939 \u092a\u0928\u094d\u0939 \u0924\u094d\u0930 \u0930\u094d\u091a \u0915\u0943\u0915\u0943 \u0921\u094d\u0921 \u0928\u094d\u0939\u0943\u0947 \u0625\u0644\u0627 \u0628\u0633\u0645 \u0627\u0644\u0644\u0647",
        "lorem \u0644\u0627 \u0628\u0633\u0645 \u0627\u0644\u0644\u0647 ipsum \u4f60\u597d1234\u4f60\u597d",
        "a\nb\rc\u0085d\u000be\ff\u2028g\u2029h\r\ni",
    };

    List<String> examples(int min, int max) {
        var result = new ArrayList<String>();
        String first = Character.toString(scalar(0));
        result.add(first.repeat(min));
        if (min==0 && max>0) result.add("");
        for (int i=1; i<=2; i++) if (min<=i && i<=max) result.add(first.repeat(i));
        for (String value : EXAMPLES) {
            int n = value.codePointCount(0,value.length());
            if (min<=n && n<=max && contains(value)) result.add(value);
        }
        return result;
    }

    int sample(Stream rng) {
        int index = size<=256 ? rng.index(size) :
            rng.unit()<.2 ? 256+rng.index(size-256) : rng.index(256);
        return scalar(index);
    }

    private static final String[] CATEGORIES =
        "Cn Lu Ll Lt Lm Lo Mn Me Mc Nd Nl No Zs Zl Zp Cc Cf - Co Cs Pd Ps Pe Pc Po Sm Sc Sk So Pi Pf".split(" ");
    private final BitSet members = new BitSet();
    final List<List<Integer>> intervals;
    final int size;
    private final int start, stop;
    private final int[] ends;

    public TextDomain(String alphabet, String codec, Integer lower, Integer upper,
                      List<String> categories, List<String> excluded, String include, String exclude) {
        int limit = switch (codec==null ? "utf-8" : codec) {
            case "ascii" -> 127;
            case "latin-1", "iso-8859-1" -> 255;
            case "utf-8" -> Character.MAX_CODE_POINT;
            default -> throw new IllegalArgumentException("Unsupported codec");
        };
        if (alphabet!=null) {
            alphabet.codePoints().forEach(members::set);
        } else {
            int lo = lower==null ? 0 : lower;
            int hi = upper==null ? limit : Math.min(limit,upper);
            if (lo<0 || lo>Character.MAX_CODE_POINT || hi<0)
                throw new IllegalArgumentException("Invalid codepoint range");
            if (lo<=hi) members.set(lo,hi+1);
            members.clear(0xd800,0xe000);
            if (categories!=null || excluded!=null) {
                var allowed = categoryMask(categories,true);
                allowed.andNot(categoryMask(excluded,false));
                for (int c=lo; c<=hi; c++)
                    if (!allowed.get(Character.getType(c))) members.clear(c);
            }
            if (exclude!=null) exclude.codePoints().forEach(members::clear);
            if (include!=null) include.codePoints().forEach(c -> {
                if (c>limit || (exclude!=null && exclude.indexOf(c)>=0))
                    throw new IllegalArgumentException("Invalid included character");
                members.set(c);
            });
        }
        if (members.intersects(SURROGATES)) throw new IllegalArgumentException("Unpaired surrogate");
        var ranges = new ArrayList<List<Integer>>();
        int count = 0;
        for (int i=members.nextSetBit(0); i>=0; ) {
            int j = members.nextClearBit(i);
            ranges.add(List.of(i,j-1));
            count += j-i;
            i = members.nextSetBit(j);
        }
        intervals = List.copyOf(ranges);
        size = count;
        start = members.get(0,'0').cardinality();
        stop = Math.min(size,1+members.get(0,'Z').cardinality());
        ends = new int[ranges.size()];
        int total = 0;
        for (int i=0; i<ends.length; i++) {
            var range = ranges.get(i);
            ends[i] = total += range.get(1)-range.get(0)+1;
        }
    }

    private static final BitSet SURROGATES = new BitSet();
    static { SURROGATES.set(0xd800,0xe000); }

    private static BitSet categoryMask(List<String> names, boolean defaultAll) {
        var mask = new BitSet();
        if (names==null) {
            if (defaultAll) mask.set(0,CATEGORIES.length);
            return mask;
        }
        for (String name : names) {
            boolean valid = false;
            for (int i=0; i<CATEGORIES.length; i++) {
                if (i!=17 && !name.isEmpty() && CATEGORIES[i].startsWith(name)) {
                    mask.set(i);
                    valid = true;
                }
            }
            if (!valid) throw new IllegalArgumentException("Unknown Unicode category "+name);
        }
        return mask;
    }

    boolean contains(String text) { return text.codePoints().allMatch(members::get); }

    int scalar(int index) {
        // Prefer the block beginning at '0', then the smaller scalars in reverse.
        if (index<stop-start) index += start;
        else if (index<stop) index = stop-1-index;
        int i = Arrays.binarySearch(ends,index+1);
        if (i<0) i = ~i;
        return intervals.get(i).get(1)+1+index-ends[i];
    }
}
