defmodule Hegel.TestCase do
  alias Hegel.Stream
  @type t :: %__MODULE__{}
  defstruct [:ref, :run_ref, is_last_run: false]

  defp state(tc), do: Process.get(tc.ref) || raise(ArgumentError, "inactive test case")

  @doc """
  Open a child stream scoped to the current callback. A child may be
  revisited after its parent or siblings draw or open additional streams.
  """
  @spec clone(t()) :: t()
  def clone(tc) do
    s = state(tc)
    if s.depth >= 100, do: throw({:hegel, :stop_test})

    {prefix, rest} =
      case s.tape do
        nil -> {nil, nil}
        [{:clone, xs} | tail] -> {xs, tail}
        [] when s.rng != nil -> {nil, nil}
        _ -> throw({:hegel, :stop_test})
      end

    ref = make_ref()
    rng = Stream.clone(s.rng, ref)

    Process.put(ref, %{
      s
      | nodes: [],
        spans: [],
        child_spans: [],
        position: 0,
        depth: s.depth + 1,
        draws: [],
        notes: [],
        limit: nil,
        collection: nil,
        tape: prefix,
        rng: rng
    })

    Process.put(tc.ref, %{
      s
      | nodes: [{:child, ref} | s.nodes],
        position: s.position + 1,
        tape: rest
    })

    %{tc | ref: ref}
  end

  # Keep each stream mutable until the callback ends. A child opened
  # early can still receive its last draw after all the other streams.
  @doc false
  def materialize(nodes) do
    Enum.reverse(nodes)
    |> Enum.map(fn
      {:child, ref} ->
        s = Process.get(ref)

        %{
          type: "clone",
          value: materialize(s.nodes),
          was_forced: false,
          constraints: %{spans: Enum.reverse(s.child_spans)}
        }

      node ->
        node
    end)
  end

  @doc false
  def close(ref) do
    if s = Process.delete(ref) do
      for {:child, child} <- s.nodes, do: close(child)
    end

    Stream.close(ref)
  end

  def draw!(tc, g), do: draw_named!(tc, nil, g)

  @doc """
  Draw a count from zero through maximum and return that many integer draws.
  With the sized option, the element maximum is divided by the count.
  The count and elements each appear separately in observations and tapes.
  """
  def draw_counted!(tc, maximum, opts \\ []) do
    sized = Keyword.validate!(opts, sized: false)[:sized]

    unless is_integer(maximum) and maximum >= 0 and is_boolean(sized),
      do: raise(ArgumentError, "expected a nonnegative integer maximum and boolean :sized")

    s = state(tc)
    if s.position == 0, do: Process.put(tc.ref, %{s | collection: {:counted, maximum, sized}})
    count = draw!(tc, Hegel.Generators.integer(min_value: 0, max_value: maximum))
    bound = if sized, do: div(maximum, max(count, 1)), else: maximum
    element = Hegel.Generators.integer(min_value: 0, max_value: bound)
    for _ <- 1..count//1, do: draw!(tc, element)
  end

  def draw_named!(tc, name, g) do
    start = state(tc)

    try do
      value = Hegel.Generator.draw!(g, tc)
      s = Process.get(start.root)
      Process.put(start.root, %{s | draws: [{name, value} | s.draws]})
      value
    after
      if start.depth > 0, do: mark_child(tc, start.position, shape(g))
    end
  end

  # The pinned frontend records primitive and direct draw labels in this
  # order, including zero-width spans when a deletion interrupts the draw.
  @labels %{
    integer: ["12151622342271564127", "4292566895643532246"],
    boolean: ["11831254163728645249", "14264759746430117512"]
  }
  defp mark_child(tc, first, kind) do
    s = state(tc)

    spans =
      Enum.reduce(Map.get(@labels, kind, []), s.child_spans, fn label, acc ->
        [[label, first, s.position, false] | acc]
      end)

    Process.put(tc.ref, %{s | child_spans: spans})
  end

  def assume(tc, true) do
    state(tc)
    :ok
  end

  def assume(tc, false) do
    state(tc)
    throw({:hegel, :assume})
  end

  def assume(_, _), do: raise(ArgumentError, "assume expects a boolean")

  def note(tc, text) do
    root = state(tc).root
    s = Process.get(root)
    Process.put(root, %{s | notes: [to_string(text) | s.notes]})
    :ok
  end

  # Keep generator and primitive groups distinct, in first-open order.
  # Constants occupy an empty span at the current position.
  @doc false
  def groups(spans) do
    ordered = Enum.reverse(spans)
    labels = ordered |> Enum.map(&elem(&1, 0)) |> Enum.uniq()
    members = Enum.group_by(ordered, &elem(&1, 0), &elem(&1, 1))

    for label <- labels,
        indices = members[label] |> Enum.reject(&is_nil/1) |> Enum.uniq() |> Enum.sort(),
        length(indices) > 1,
        do: indices
  end

  defp mark(tc, labels, empty \\ false) do
    s = state(tc)
    i = {s.position, if(empty, do: s.position, else: s.position + 1)}
    spans = Enum.reduce(labels, s.spans, fn label, acc -> [{label, i} | acc] end)
    Process.put(tc.ref, %{s | spans: spans})
  end

  @doc "Track a generator range, registering parents before their children."
  def span(tc, label, fun) do
    s = state(tc)
    Process.put(tc.ref, %{s | spans: [{label, nil} | s.spans]})

    try do
      fun.()
    after
      t = state(tc)
      Process.put(tc.ref, %{t | spans: [{label, {s.position, t.position}} | t.spans]})
    end
  end

  @doc false
  def shape(%{shape: label}) when not is_nil(label), do: label
  def shape(%{basic: %{schema: schema}}), do: shape(schema)
  def shape(%{type: :tuple, elements: xs}), do: {:tuple, Enum.map(xs, &shape/1)}
  def shape(%{type: :one_of, generators: xs}), do: {:one_of, Enum.map(xs, &shape/1)}
  def shape(%{labels: [label | _]}), do: label
  def shape(%{type: label}), do: label
  def shape(_), do: :composite

  @doc false
  def index(tc, n) when n > 0,
    do: generate_raw!(tc, %{type: :integer, labels: [:int], min_value: 0, max_value: n - 1})

  def generate_raw!(tc, %{type: :constant, value: value}) do
    mark(tc, [:constant], true)
    value
  end

  def generate_raw!(tc, %{type: :tuple, elements: elements} = schema),
    do: span(tc, shape(schema), fn -> Enum.map(elements, &generate_raw!(tc, &1)) end)

  def generate_raw!(tc, %{type: :one_of, generators: sources} = schema) do
    span(tc, shape(schema), fn ->
      index = index(tc, length(sources))
      {index, generate_raw!(tc, Enum.fetch!(sources, index))}
    end)
  end

  def generate_raw!(tc, %{type: :integer, min_value: lo, max_value: hi} = schema) do
    mark(tc, Map.get(schema, :labels, [:integer, :int]))

    choice(
      tc,
      "integer",
      %{min_value: lo, max_value: hi, shrink_towards: 0, weights: nil},
      false,
      &Stream.integer(&1, lo, hi),
      &(is_integer(&1) and &1 >= lo and &1 <= hi),
      Map.get(schema, :dependent, false)
    )
  end

  def generate_raw!(tc, %{type: :boolean, p: p} = schema) do
    mark(tc, Map.get(schema, :labels, [:boolean, :bool]))
    forced = p == 0 or p == 1

    choice(
      tc,
      "boolean",
      %{p: p},
      forced,
      fn rng -> p == 1 or (not forced and rng != nil and Stream.coin(rng, p)) end,
      fn v -> is_boolean(v) and (not forced or v == (p == 1)) end
    )
  end

  def generate_raw!(tc, %{type: :boolean}), do: generate_raw!(tc, %{type: :boolean, p: 0.5})

  @doc false
  def tree_target(tc, maximum) do
    mark(tc, [:int])

    choice(
      tc,
      "integer",
      %{min_value: 2, max_value: maximum, shrink_towards: 0, weights: nil},
      false,
      &Stream.uniform_target(&1, maximum),
      &(is_integer(&1) and &1 >= 2 and &1 <= maximum)
    )
  end

  @doc false
  def tree_branch?(tc, p) do
    tree_flag(tc, p, p == 0, fn rng -> rng != nil and Stream.coin(rng, p) end)
  end

  @doc false
  def tree_retry?(tc, retry, forced) do
    tree_flag(tc, 0.5, forced, fn rng -> rng != nil and retry end)
  end

  # Tree and collection limits decide the flag independently of the tape.
  # Advance over one slot if present and record the canonical decision.
  defp forced_flag(tc, p, value) do
    s = state(tc)
    if s.position == s.limit, do: throw({:hegel, :stop_test})

    tape =
      case s.tape do
        [_ | rest] -> rest
        other -> other
      end

    record(tc, s, tape, "boolean", %{p: p}, true, value)
  end

  defp tree_flag(tc, p, true, _) do
    mark(tc, [:bool])
    forced_flag(tc, p, false)
  end

  defp tree_flag(tc, p, false, generate) do
    mark(tc, [:bool])
    choice(tc, "boolean", %{p: p}, false, generate, &is_boolean/1)
  end

  @doc false
  def draw_list(tc, g, min_size, max_size, grouped) do
    start = state(tc).position
    gap = min(max(min_size, 5), (max_size - min_size) / 2)
    p = 1 - 1 / (2 + gap)
    result = collect(tc, g, min_size, max_size, p, 0, [])
    s = state(tc)

    if start == 0 do
      Process.put(tc.ref, %{s | collection: {min_size, max_size, p, grouped, s.position}})
    end

    result
  end

  defp collect(tc, g, low, high, p, i, acc) do
    more = more?(tc, low, high, p, i)

    if more do
      collect(tc, g, low, high, p, i + 1, [Hegel.Generator.draw!(g, tc) | acc])
    else
      Enum.reverse(acc)
    end
  end

  @doc false
  def more?(tc, low, high, p, i, stop \\ false) do
    cond do
      stop and i < low ->
        throw({:hegel, :stop_test})

      low == high ->
        i < high

      # Replay may supply a missing forced stop. A shrink probe must
      # still interrupt at the end of its candidate.
      (i < low or stop or i >= high) and state(tc).replay ->
        forced_flag(tc, p, i < low)

      true ->
        required = i < low
        forced = required or stop or i >= high

        choice(
          tc,
          "boolean",
          %{p: p},
          forced,
          fn rng -> required or (not forced and rng != nil and Stream.continue_list(rng, p)) end,
          fn x -> is_boolean(x) and (not forced or x == required) end
        )
    end
  end

  @doc false
  def sized(tc, kind, constraints, generate, valid) do
    mark(tc, [kind])
    choice(tc, kind, constraints, false, generate, valid, true)
  end

  defp choice(tc, kind, constraints, forced, generate, valid, dependent \\ false) do
    s = state(tc)

    if s.position == s.limit, do: throw({:hegel, :stop_test})

    {x, tape} =
      case s.tape do
        nil -> {generate.(s.rng), nil}
        [{:bytes, v} | rest] when kind == "bytes" -> {v, rest}
        [{:string, v} | rest] when kind == "string" -> {v, rest}
        [v | rest] -> {v, rest}
        [] when s.rng != nil -> {generate.(s.rng), nil}
        [] -> throw({:hegel, :stop_test})
      end

    # A generated prefix may change the interval of a later draw. Replay stays strict.
    x =
      if s.tape != nil and s.rng != nil and not valid.(x) do
        cond do
          forced or dependent ->
            generate.(nil)

          kind == "boolean" ->
            true

          true ->
            center = generate.(nil)

            if center < constraints.max_value,
              do: center + 1,
              else: max(center - 1, constraints.min_value)
        end
      else
        x
      end

    if not valid.(x), do: throw({:hegel, :stop_test})
    record(tc, s, tape, kind, constraints, forced, x)
  end

  defp record(tc, s, tape, kind, constraints, forced, x) do
    node = %{type: kind, value: x, constraints: constraints, was_forced: forced}
    Process.put(tc.ref, %{s | nodes: [node | s.nodes], position: s.position + 1, tape: tape})
    x
  end
end
