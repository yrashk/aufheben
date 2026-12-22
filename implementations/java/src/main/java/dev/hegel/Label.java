package dev.hegel;

import java.util.concurrent.ConcurrentHashMap;

/**
 * Span labels for {@link TestCase#span(long, java.util.function.Supplier)} and {@link
 * TestCase#startSpan(long)}.
 *
 * Names use UTF-8 bytes. Combined labels use little-endian words.
 */
public final class Label {
    private static final ConcurrentHashMap<String, Long> NAMED = new ConcurrentHashMap<>();

    private Label() {}

    /** A variable-length list: {@code of("hegel.lists")}. */
    public static final long LIST = 0x4ccf178a8c755675L;

    /** A set: {@code of("hegel.sets")}. */
    public static final long SET = 0x8c7bf6e4c7f30665L;

    /** A map: {@code of("hegel.dicts")}. */
    public static final long MAP = 0x68e71e450ea5be6dL;

    /** A fixed-arity tuple: {@code of("hegel.tuples")}. */
    public static final long TUPLE = 0xd8fa223d51dda37bL;

    /** A choice between alternative generators: {@code of("hegel.one_of")}. */
    public static final long ONE_OF = 0xf96229f21f87bc20L;

    /** An optional value: {@code of("hegel.optional")}. */
    public static final long OPTIONAL = 0x46ac6fb1a1222720L;

    /** A record-like structure with a fixed set of named fields: {@code of("hegel.fixed_dicts")}. */
    public static final long FIXED_DICT = 0x4588f998f6874808L;

    /** A draw whose generator depends on an earlier draw: {@code of("hegel.flat_map")}. */
    public static final long FLAT_MAP = 0xe85be60d862e687aL;

    /** A draw filtered by a predicate, combined with the label of the generator it filters: {@code of("hegel.filter")}. */
    public static final long FILTER = 0x954d8384f16a15feL;

    /** One attempt of a filtered draw, discarded when the predicate rejects its value: {@code of("hegel.filter.attempt")}. */
    public static final long FILTER_ATTEMPT = 0x8b6a04585682cd19L;

    /** A draw transformed by a function: {@code of("hegel.map")}. */
    public static final long MAPPED = 0x46ef1386be65f262L;

    /** A value sampled from a fixed collection: {@code of("hegel.sampled_from")}. */
    public static final long SAMPLED_FROM = 0xf9573be7fe320c77L;

    /** One rule invocation of a stateful test: {@code of("hegel.stateful.rule")}. */
    public static final long STATEFUL_RULE = 0xbd20e256d6f482f8L;

    /** A recursive value or one of its subtrees ({@link Generators#recursive}): {@code of("hegel.recursive")}. */
    public static final long RECURSIVE = 0xbbdcc6e73a04d5a8L;

    /** A permutation of a fixed list ({@link Generators#permutations}): {@code of("hegel.permutation")}. */
    public static final long PERMUTATION = 0xb027cceaf4155d40L;

    /** A subsequence of a fixed list ({@link Generators#subsequences}): {@code of("hegel.subsequence")}. */
    public static final long SUBSEQUENCE = 0xd25dd251af3d131fL;

    /** A sample of a fixed list ({@link Generators#samples}): {@code of("hegel.sample")}. */
    public static final long SAMPLE = 0x7689a4323364eda6L;

    /** A fixed-length array ({@link Generators#arrays}): {@code of("hegel.array")}. */
    public static final long ARRAY = 0x5a6e9dc8e669fff1L;

    /** A value built imperatively from several draws ({@link Generators#composite}): {@code of("hegel.composite")}. */
    public static final long COMPOSITE = 0x28e766540c9ffb4fL;

    /** A generator defined later, for forward references ({@link Generators#deferred}): {@code of("hegel.deferred")}. */
    public static final long DEFERRED = 0xb96dc18ba2ffa9f7L;

    /** A string matching a Lark grammar ({@link Generators#fromLark}): {@code of("hegel.from_lark")}. */
    public static final long FROM_LARK = 0x8fc2df1e0331ed41L;

    /** A non-consuming draw from a stateful test's {@link Pool} ({@link Pool#reusable}): {@code of("hegel.pool.values_reusable")}. */
    public static final long POOL_VALUES_REUSABLE = 0x7f9558f7787b8b82L;

    /** A consuming draw from a stateful test's {@link Pool} ({@link Pool#consuming}): {@code of("hegel.pool.values_consumed")}. */
    public static final long POOL_VALUES_CONSUMED = 0x06d5135fb19072d1L;

    /** A lambda generator, which has no class name to be labelled by ({@link Generator#label}): {@code of("hegel.generator")}. */
    public static final long GENERATOR = 0xb86174e143a64e31L;

    /** A zone and a wall-clock time in it ({@link Generators.Temporals#zonedDatetimes}). */
    public static final long ZONED_DATETIME = of("dev.hegel.zoned_datetime");

    /**
     * Mint a stable label from a name: the engine's {@code hegel_label_from_name}, the 64-bit FNV-1a
     * hash of its UTF-8 bytes. The same name always yields the same label, so a frontend can label
     * its generators by fully-qualified name.
     *
     * @param name the label's name
     * @return the label
     */
    public static long of(String name) {
        Long label = NAMED.get(name);
        if (label == null) {
            label = hash(name.getBytes(java.nio.charset.StandardCharsets.UTF_8));
            NAMED.put(name, label);
        }
        return label;
    }

    private static long hash(byte[] bytes) {
        long h = 0xcbf29ce484222325L;
        for (byte b : bytes) h = (h ^ (b & 255)) * 0x100000001b3L;
        return h;
    }

    public static long combine(long... labels) {
        var buffer = java.nio.ByteBuffer.allocate(8 * labels.length).order(java.nio.ByteOrder.LITTLE_ENDIAN);
        for (long label : labels) buffer.putLong(label);
        return hash(buffer.array());
    }
}
