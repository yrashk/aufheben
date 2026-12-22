package dev.hegel;

import dev.hegel.generators.*;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Function;

public final class Generators {
    private Generators() {}
    public static FloatGenerator floats() { return new FloatGenerator(); }
    public static DoubleGenerator doubles() { return new DoubleGenerator(); }
    public static TextGenerator text() { return new TextGenerator(0,-1,null,null,null,null,null,null); }
    public static TextGenerator characters() { return text().minSize(1).maxSize(1); }
    public static BinaryGenerator binary() { return new BinaryGenerator(0,-1); }
    public static UuidGenerator uuids() { return new UuidGenerator(); }
    public static IpAddressGenerator ipAddresses() { return new IpAddressGenerator(null); }
    public static <T> ListGenerator<T> lists(Generator<T> element) { return new ListGenerator<>(element,0,-1); }
    public static IntegerGenerator integers() { return new IntegerGenerator(Integer.MIN_VALUE, Integer.MAX_VALUE); }
    public static LongGenerator longs() { return new LongGenerator(Long.MIN_VALUE, Long.MAX_VALUE); }
    public static BigIntegerGenerator bigIntegers() { return new BigIntegerGenerator(null, null); }
    public static PrintableGenerator<Boolean> booleans() { return new BooleanGenerator(); }
    public static PrintableGenerator<Boolean> booleans(double p) { return weightedBooleans(p); }
    public static PrintableGenerator<Boolean> weightedBooleans(double p) { return new BooleanGenerator(p); }

    /**
     * Always generates the same value, ignoring the engine's choice.
     *
     * @param value the constant value
     * @param <T> the value type
     * @return a constant generator
     */
    public static <T> PrintableGenerator<T> just(T value) {
        return new ConstantGenerator<>(value);
    }

    /**
     * Always generates {@code null}, for example as one alternative of a {@link #oneOf}.
     *
     * @param <T> the value type
     * @return a generator of {@code null}
     */
    public static <T> PrintableGenerator<T> nulls() {
        return new ConstantGenerator<>(null);
    }

    /**
     * Picks one of the given values (the first is the simplest for shrinking).
     *
     * @param values the candidate values
     * @param <T> the value type
     * @return a sampling generator
     */
    @SafeVarargs
    public static <T> PrintableGenerator<T> sampledFrom(T... values) {
        return sampledFrom(List.of(values));
    }

    /**
     * Picks one of the given values (the first is the simplest for shrinking).
     *
     * @param values the candidate values
     * @param <T> the value type
     * @return a sampling generator
     */
    public static <T> PrintableGenerator<T> sampledFrom(List<T> values) {
        if (values.isEmpty()) {
            throw new IllegalArgumentException("sampledFrom requires a non-empty collection");
        }
        return new SampledFromGenerator<>(values);
    }

    /**
     * Chooses among alternative generators of a common type.
     *
     * @param options the alternative generators
     * @param <T> the value type
     * @return a one-of generator
     */
    @SafeVarargs
    @SuppressWarnings("unchecked")
    public static <T> PrintableGenerator<T> oneOf(Generator<? extends T>... options) {
        List<Generator<T>> list = new ArrayList<>(options.length);
        for (Generator<? extends T> g : options) {
            list.add((Generator<T>) g);
        }
        return new OneOfGenerator<>(list);
    }

    /**
     * Generates a typed pair, drawing each element from its generator.
     *
     * @param a the first-element generator
     * @param b the second-element generator
     * @param <A> the first-element type
     * @param <B> the second-element type
     * @return a generator of {@link Tuple2}
     */
    @SuppressWarnings("unchecked")
    public static <A, B> PrintableGenerator<Tuple2<A, B>> tuples(Generator<A> a, Generator<B> b) {
        return new TupleGenerator<>("Tuple2", List.of(a, b), parts -> new Tuple2<>((A) parts.get(0), (B) parts.get(1)));
    }

    /**
     * Generates a typed triple, drawing each element from its generator.
     *
     * @param a the first-element generator
     * @param b the second-element generator
     * @param c the third-element generator
     * @param <A> the first-element type
     * @param <B> the second-element type
     * @param <C> the third-element type
     * @return a generator of {@link Tuple3}
     */
    @SuppressWarnings("unchecked")
    public static <A, B, C> PrintableGenerator<Tuple3<A, B, C>> tuples(Generator<A> a, Generator<B> b, Generator<C> c) {
        return new TupleGenerator<>(
                "Tuple3",
                List.of(a, b, c),
                parts -> new Tuple3<>((A) parts.get(0), (B) parts.get(1), (C) parts.get(2)));
    }

    /**
     * Generates a typed 4-tuple, drawing each element from its generator.
     *
     * @param a the first-element generator
     * @param b the second-element generator
     * @param c the third-element generator
     * @param d the fourth-element generator
     * @param <A> the first-element type
     * @param <B> the second-element type
     * @param <C> the third-element type
     * @param <D> the fourth-element type
     * @return a generator of {@link Tuple4}
     */
    @SuppressWarnings("unchecked")
    public static <A, B, C, D> PrintableGenerator<Tuple4<A, B, C, D>> tuples(
            Generator<A> a, Generator<B> b, Generator<C> c, Generator<D> d) {
        return new TupleGenerator<>(
                "Tuple4",
                List.of(a, b, c, d),
                parts -> new Tuple4<>((A) parts.get(0), (B) parts.get(1), (C) parts.get(2), (D) parts.get(3)));
    }

    /**
     * Generates a typed 5-tuple, drawing each element from its generator.
     *
     * @param a the first-element generator
     * @param b the second-element generator
     * @param c the third-element generator
     * @param d the fourth-element generator
     * @param e the fifth-element generator
     * @param <A> the first-element type
     * @param <B> the second-element type
     * @param <C> the third-element type
     * @param <D> the fourth-element type
     * @param <E> the fifth-element type
     * @return a generator of {@link Tuple5}
     */
    @SuppressWarnings("unchecked")
    public static <A, B, C, D, E> PrintableGenerator<Tuple5<A, B, C, D, E>> tuples(
            Generator<A> a, Generator<B> b, Generator<C> c, Generator<D> d, Generator<E> e) {
        return new TupleGenerator<>(
                "Tuple5",
                List.of(a, b, c, d, e),
                parts -> new Tuple5<>(
                        (A) parts.get(0), (B) parts.get(1), (C) parts.get(2), (D) parts.get(3), (E) parts.get(4)));
    }

    /**
     * Generates a typed 6-tuple, drawing each element from its generator.
     *
     * @param a the first-element generator
     * @param b the second-element generator
     * @param c the third-element generator
     * @param d the fourth-element generator
     * @param e the fifth-element generator
     * @param f the sixth-element generator
     * @param <A> the first-element type
     * @param <B> the second-element type
     * @param <C> the third-element type
     * @param <D> the fourth-element type
     * @param <E> the fifth-element type
     * @param <F> the sixth-element type
     * @return a generator of {@link Tuple6}
     */
    @SuppressWarnings("unchecked")
    public static <A, B, C, D, E, F> PrintableGenerator<Tuple6<A, B, C, D, E, F>> tuples(
            Generator<A> a, Generator<B> b, Generator<C> c, Generator<D> d, Generator<E> e, Generator<F> f) {
        return new TupleGenerator<>(
                "Tuple6",
                List.of(a, b, c, d, e, f),
                parts -> new Tuple6<>(
                        (A) parts.get(0), (B) parts.get(1), (C) parts.get(2), (D) parts.get(3), (E) parts.get(4), (F)
                                parts.get(5)));
    }

    /**
     * Generates a typed 7-tuple, drawing each element from its generator.
     *
     * @param a the first-element generator
     * @param b the second-element generator
     * @param c the third-element generator
     * @param d the fourth-element generator
     * @param e the fifth-element generator
     * @param f the sixth-element generator
     * @param g the seventh-element generator
     * @param <A> the first-element type
     * @param <B> the second-element type
     * @param <C> the third-element type
     * @param <D> the fourth-element type
     * @param <E> the fifth-element type
     * @param <F> the sixth-element type
     * @param <G> the seventh-element type
     * @return a generator of {@link Tuple7}
     */
    @SuppressWarnings("unchecked")
    public static <A, B, C, D, E, F, G> PrintableGenerator<Tuple7<A, B, C, D, E, F, G>> tuples(
            Generator<A> a,
            Generator<B> b,
            Generator<C> c,
            Generator<D> d,
            Generator<E> e,
            Generator<F> f,
            Generator<G> g) {
        return new TupleGenerator<>(
                "Tuple7",
                List.of(a, b, c, d, e, f, g),
                parts -> new Tuple7<>(
                        (A) parts.get(0),
                        (B) parts.get(1),
                        (C) parts.get(2),
                        (D) parts.get(3),
                        (E) parts.get(4),
                        (F) parts.get(5),
                        (G) parts.get(6)));
    }

    /**
     * Generates a typed 8-tuple, drawing each element from its generator.
     *
     * @param a the first-element generator
     * @param b the second-element generator
     * @param c the third-element generator
     * @param d the fourth-element generator
     * @param e the fifth-element generator
     * @param f the sixth-element generator
     * @param g the seventh-element generator
     * @param h the eighth-element generator
     * @param <A> the first-element type
     * @param <B> the second-element type
     * @param <C> the third-element type
     * @param <D> the fourth-element type
     * @param <E> the fifth-element type
     * @param <F> the sixth-element type
     * @param <G> the seventh-element type
     * @param <H> the eighth-element type
     * @return a generator of {@link Tuple8}
     */
    @SuppressWarnings("unchecked")
    public static <A, B, C, D, E, F, G, H> PrintableGenerator<Tuple8<A, B, C, D, E, F, G, H>> tuples(
            Generator<A> a,
            Generator<B> b,
            Generator<C> c,
            Generator<D> d,
            Generator<E> e,
            Generator<F> f,
            Generator<G> g,
            Generator<H> h) {
        return new TupleGenerator<>(
                "Tuple8",
                List.of(a, b, c, d, e, f, g, h),
                parts -> new Tuple8<>(
                        (A) parts.get(0),
                        (B) parts.get(1),
                        (C) parts.get(2),
                        (D) parts.get(3),
                        (E) parts.get(4),
                        (F) parts.get(5),
                        (G) parts.get(6),
                        (H) parts.get(7)));
    }

    /**
     * Generates fixed-length heterogeneous tuples as {@code List<Object>}. This variadic form is the
     * fallback for arities above {@link Tuple8 eight}; for two to eight elements prefer the typed
     * {@code tuples} overloads, which return a {@code TupleN} record with statically-typed accessors.
     *
     * @param generators one generator per position
     * @return a tuple generator
     */
    public static PrintableGenerator<List<Object>> tuples(Generator<?>... generators) {
        return new TupleGenerator<>(List.of(generators), parts -> parts);
    }

    /**
     * Generates permutations of {@code elements}: each list holds every element, in an order the
     * engine chooses, shrinking toward the original order.
     *
     * @param elements the elements to permute
     * @param <T> the element type
     * @return a permutation generator
     */
    public static <T> PrintableGenerator<List<T>> permutations(List<T> elements) {
        return new PermutationGenerator<>(elements);
    }

    /**
     * Generates permutations of {@code elements}: each list holds every element, in an order the
     * engine chooses, shrinking toward the original order.
     *
     * @param elements the elements to permute
     * @param <T> the element type
     * @return a permutation generator
     */
    @SafeVarargs
    public static <T> PrintableGenerator<List<T>> permutations(T... elements) {
        return permutations(List.of(elements));
    }

    /**
     * Generates subsequences of {@code elements}: lists of some of the elements, each used at most
     * once, in their original order, shrinking toward fewer elements taken from earlier in the list.
     * Narrow the length with the fluent methods on {@link SubsequenceGenerator}; it is capped at the
     * number of elements.
     *
     * @param elements the elements to pick from
     * @param <T> the element type
     * @return a subsequence generator
     */
    public static <T> SubsequenceGenerator<T> subsequences(List<T> elements) {
        return new SubsequenceGenerator<>(elements, 0, -1L);
    }

    /**
     * Generates subsequences of {@code elements}: lists of some of the elements, each used at most
     * once, in their original order, shrinking toward fewer elements taken from earlier in the list.
     * Narrow the length with the fluent methods on {@link SubsequenceGenerator}; it is capped at the
     * number of elements.
     *
     * @param elements the elements to pick from
     * @param <T> the element type
     * @return a subsequence generator
     */
    @SafeVarargs
    public static <T> SubsequenceGenerator<T> subsequences(T... elements) {
        return subsequences(List.of(elements));
    }

    /**
     * Generates samples of {@code elements}: lists of elements chosen from it, with replacement
     * unless {@link SampleGenerator#withoutReplacement()} is called, shrinking toward fewer elements
     * taken from earlier in the list. Narrow the length with the fluent methods on {@link
     * SampleGenerator}.
     *
     * @param elements the elements to sample from
     * @param <T> the element type
     * @return a sample generator
     */
    public static <T> SampleGenerator<T> samples(List<T> elements) {
        return new SampleGenerator<>(elements, 0, -1L, true);
    }

    /**
     * Generates samples of {@code elements}: lists of elements chosen from it, with replacement
     * unless {@link SampleGenerator#withoutReplacement()} is called, shrinking toward fewer elements
     * taken from earlier in the list. Narrow the length with the fluent methods on {@link
     * SampleGenerator}.
     *
     * @param elements the elements to sample from
     * @param <T> the element type
     * @return a sample generator
     */
    @SafeVarargs
    public static <T> SampleGenerator<T> samples(T... elements) {
        return samples(List.of(elements));
    }

    /**
     * Generates sets of distinct elements.
     *
     * @param element the element generator
     * @param <T> the element type
     * @return a set generator
     */
    public static <T> SetGenerator<T> sets(Generator<T> element) {
        return new SetGenerator<>(element, 0, -1L);
    }

    /**
     * Generates maps from {@code keys} to {@code values}.
     *
     * @param keys the key generator
     * @param values the value generator
     * @param <K> the key type
     * @param <V> the value type
     * @return a map generator
     */
    public static <K, V> MapGenerator<K, V> maps(Generator<K> keys, Generator<V> values) {
        return new MapGenerator<>(keys, values, 0, -1L);
    }

    /**
     * Creates a forward reference for building self-recursive or mutually recursive generators. Pass
     * the returned {@link Deferred} into other generators, then call {@link Deferred#set} once with
     * the real implementation.
     *
     * @param <T> the value type
     * @return a deferred generator reference
     */
    public static <T> Deferred<T> deferred() {
        return new Deferred<>();
    }

    /**
     * Generates recursively defined data, such as trees or JSON documents. {@code base} generates
     * the leaves; {@code extend} builds one level of structure: given a generator of sub-values of
     * the same type, it returns a generator that combines some number of them into a compound
     * value. It is called afresh for each branch.
     *
     * <pre>{@code
     * Generator<Tree> trees = recursive(
     *         integers().map(Leaf::new),
     *         subtrees -> lists(subtrees).maxSize(3).map(Node::new));
     * }</pre>
     *
     * <p>Sizes range from a single leaf up to the limits set by {@link RecursiveGenerator#maxDepth}
     * and {@link RecursiveGenerator#maxLeaves}. For mutually recursive generators, use {@link
     * #deferred()}.
     *
     * @param base the leaf generator
     * @param extend builds a branch from a generator of sub-values
     * @param <T> the value type
     * @return a recursive generator
     */
    public static <T> RecursiveGenerator<T> recursive(
            Generator<T> base, Function<Generator<T>, ? extends Generator<T>> extend) {
        return new RecursiveGenerator<>(
                base, extend, RecursiveGenerator.DEFAULT_MAX_DEPTH, RecursiveGenerator.DEFAULT_MAX_LEAVES);
    }
}
