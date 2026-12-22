defmodule Hegel.TestCase do
  alias Hegel.Stream
  @type t :: %__MODULE__{}
  defstruct [:ref, :run_ref, is_last_run: false]

  defp state(tc), do: Process.get(tc.ref) || raise(ArgumentError, "inactive test case")
  def draw!(tc, g), do: draw_named!(tc, nil, g)

  def draw_named!(tc, name, g) do
    state(tc)
    value = Hegel.Generator.draw!(g, tc)
    s = state(tc)
    Process.put(tc.ref, %{s | draws: [{name, value} | s.draws]})
    value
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
    s = state(tc)
    Process.put(tc.ref, %{s | notes: [to_string(text) | s.notes]})
    :ok
  end

  # Keep generator and primitive groups distinct, in first-open order.
  # Constants occupy an empty span at the current position.
  @doc false
  def groups(spans) do
    ordered = Enum.reverse(spans)
    labels = ordered |> Enum.map(&elem(&1, 0)) |> Enum.uniq()
    members = Enum.group_by(ordered, &elem(&1, 0), &elem(&1, 1))
    for label <- labels, indices = Enum.uniq(members[label]), length(indices) > 1, do: indices
  end

  defp mark(tc, labels, empty \\ false) do
    s = state(tc)
    i = if empty, do: {:empty, s.position}, else: s.position
    spans = Enum.reduce(labels, s.spans, fn label, acc -> [{label, i} | acc] end)
    Process.put(tc.ref, %{s | spans: spans})
  end

  def generate_raw!(tc, %{type: :constant, value: value}) do
    mark(tc, [:constant], true)
    value
  end

  def generate_raw!(tc, %{type: :tuple, elements: elements}),
    do: Enum.map(elements, &generate_raw!(tc, &1))

  def generate_raw!(tc, %{type: :one_of, generators: sources}) do
    index = generate_raw!(tc, %{type: :integer, min_value: 0, max_value: length(sources) - 1})
    {index, generate_raw!(tc, Enum.fetch!(sources, index))}
  end

  def generate_raw!(tc, %{type: :integer, min_value: lo, max_value: hi} = schema) do
    mark(tc, Map.get(schema, :labels, [:integer, :int]))

    choice(
      tc,
      "integer",
      %{min_value: lo, max_value: hi, shrink_towards: 0, weights: nil},
      false,
      &Stream.integer(&1, lo, hi),
      &(is_integer(&1) and &1 >= lo and &1 <= hi)
    )
  end

  def generate_raw!(tc, %{type: :boolean, p: p}) do
    mark(tc, [:boolean, :bool])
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
    more =
      if low == high do
        i < high
      else
        required = i < low
        forced = required or i >= high
        # Continuations have a choice position but no element mutation span.
        choice(
          tc,
          "boolean",
          %{p: p},
          forced,
          fn rng -> required or (not forced and rng != nil and Stream.continue_list(rng, p)) end,
          fn x -> is_boolean(x) and (not forced or x == required) end
        )
      end

    if more do
      collect(tc, g, low, high, p, i + 1, [Hegel.Generator.draw!(g, tc) | acc])
    else
      Enum.reverse(acc)
    end
  end

  defp choice(tc, kind, constraints, forced, generate, valid) do
    s = state(tc)

    {x, tape} =
      case s.tape do
        nil -> {generate.(s.rng), nil}
        [v | rest] -> {v, rest}
        [] -> throw({:hegel, :stop_test})
      end

    # A generated prefix may change the interval of a later draw. Replay stays strict.
    x =
      if s.tape != nil and s.rng != nil and kind == "integer" and not valid.(x),
        do: generate.(nil),
        else: x

    if not valid.(x), do: throw({:hegel, :stop_test})
    node = %{type: kind, value: x, constraints: constraints, was_forced: forced}
    Process.put(tc.ref, %{s | nodes: [node | s.nodes], position: s.position + 1, tape: tape})
    x
  end
end
