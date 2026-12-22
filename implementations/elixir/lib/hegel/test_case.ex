defmodule Hegel.TestCase do
  alias Hegel.Stream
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

  def generate_raw!(tc, %{type: :integer, min_value: lo, max_value: hi}) do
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

  defp choice(tc, kind, constraints, forced, generate, valid) do
    s = state(tc)

    {x, tape} =
      case s.tape do
        nil -> {generate.(s.rng), nil}
        [v | rest] -> {v, rest}
        [] -> throw({:hegel, :stop_test})
      end

    # A generated prefix may change the interval of a later draw. Replay stays strict.
    x = if s.tape != nil and s.rng != nil and kind == "integer" and not valid.(x),
      do: generate.(nil), else: x
    if not valid.(x), do: throw({:hegel, :stop_test})
    node = %{type: kind, value: x, constraints: constraints, was_forced: forced}
    Process.put(tc.ref, %{s | nodes: [node | s.nodes], tape: tape})
    x
  end
end
