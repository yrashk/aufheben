# Elixir with adapted generators

<!-- manual:2 -->

A delivery may go to a home or a locker. Generate the destination and parcel weight together so the property sees a complete shipment.

## Set up

Use Elixir 1.19 with Mix and Erlang/OTP 28. No Hex packages are needed. Run the commands from the adapted Mix project so it loads the intended `Hegel.Generators` module. Start at the repository root.

```sh
cd implementations/elixir/adapted
mix compile
```

## Write a property

Create `delivery.exs`.

```elixir
alias Hegel.{Generators, TestCase}

# One draw from this tuple supplies both the destination and the weight.
shipment = Generators.tuple([
  Generators.sampled_from([:home, :locker]),
  Generators.integer(min_value: 1, max_value: 20)
])

property = fn tc ->
  {destination, kg} = TestCase.draw!(tc, shipment)
  unless destination in [:home, :locker] and kg in 1..20 do
    raise "invalid delivery #{inspect({destination, kg})}"
  end
end

:ok = Hegel.test!(property, seed: 7, test_cases: 64, print_blob: false)
IO.puts("64 deliveries passed")
```

`sampled_from/1` supplies a destination. `integer/1` supplies a weight in kilograms, including both endpoints. The tuple pattern unpacks both values and the check raises if either falls outside the delivery rules.

## Run it

```sh
mix run delivery.exs
```

Expect `64 deliveries passed`.

## See it fail

Change only the condition to `destination in [:home] and kg in 1..20`. Rerun the command. The message is `invalid delivery {:locker, 1}`. The parcel weighs one kilogram, so only its destination fails the rule. Restore `:locker` to the list of allowed destinations.

## Try it yourself

Add `:shop` to the generator. Run once before updating the assertion to find out whether the check catches a new destination.

## Test a function

Create `postage.exs`. The first five kilograms ship for 500 cents. Every extra kilogram costs 100 cents. Check the price change at each step.

```elixir
alias Hegel.{Generators, TestCase}

defmodule Postage do
  def cents(kg), do: 500 + 100 * max(kg - 5, 0)
end

property = fn tc ->
  # Include weights below and above the five kilogram boundary.
  kg = TestCase.draw!(tc, Generators.integer(min_value: 1, max_value: 19))
  extra = Postage.cents(kg + 1) - Postage.cents(kg)
  expected = if kg < 5, do: 0, else: 100
  unless extra == expected, do: raise("wrong step after #{kg} kg")
end

:ok = Hegel.test!(property, seed: 7, test_cases: 64, print_blob: false)
IO.puts("64 prices passed")
```

```sh
mix run postage.exs
```

Expect `64 prices passed`. Change `kg - 5` to `kg - 4` and rerun. The price rises between four and five kilograms, one step too early. Restore `kg - 5`.

## What could still pass?

Adding 100 cents to every price leaves every difference unchanged. Anchor the calculation with a separate check that one kilogram costs 500 cents.

## Repeat a failure

Leave the failing edit in place and rerun `mix run postage.exs` with seed `7` and 64 cases. To save the reduced example, change `print_blob: false` to `print_blob: true`. Replace the `Hegel.test!` line with `Hegel.replay_blob!(property, saved)` after binding `saved` to the printed string. Replay takes no seed. It raises `Hegel.Failure` again if the bug remains and returns `:ok` after the fix. There is no automatic example database.
