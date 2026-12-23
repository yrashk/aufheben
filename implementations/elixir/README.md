# Elixir

<!-- manual:2 -->

A train timetable stores minutes after midnight. Check that splitting a time into an hour and a minute preserves the original value.

## Set up

Use Elixir 1.19 with Mix and Erlang/OTP 28. No Hex packages are needed. Start at the repository root.

```sh
cd implementations/elixir
mix compile
```

## Write a property

Create `clock.exs`.

```elixir
alias Hegel.{Generators, TestCase}

times = Generators.integer(min_value: 0, max_value: 1439)
property = fn tc ->
  # Draw from the current case to keep the minute available for replay.
  time = TestCase.draw!(tc, times)
  hour = div(time, 60)
  minute = rem(time, 60)
  unless 60 * hour + minute == time, do: raise("lost minutes at #{time}")
end

:ok = Hegel.test!(property, seed: 7, test_cases: 64, print_blob: false)
IO.puts("64 times passed")
```

`TestCase.draw!/2` picks one of the 1,440 minutes in a day. The integer quotient gives the hour. The remainder gives the minutes that must be added back.

## Run it

```sh
mix run clock.exs
```

Expect `64 times passed`.

## See it fail

Remove `+ minute` from the equality and rerun. Hegel reports `lost minutes at 1` because the first minute after midnight rounds down to zero hours. Restore `+ minute`.

## Try it yourself

Add `unless minute in 0..59, do: raise("bad minute")` after the remainder calculation. Widen the generator to include negative offsets and compare `rem/2` with `Integer.mod/2`.

## Test a function

Create `bins.exs`. Each storage bin holds six objects. Test that the fewest bins needed leave between zero and five unused spaces.

```elixir
alias Hegel.{Generators, TestCase}

defmodule Storage do
  def bins(n), do: div(n + 5, 6)
end

property = fn tc ->
  # Keep the draw inside the callback so each case exercises a fresh input.
  n = TestCase.draw!(tc, Generators.integer(min_value: 0, max_value: 100))
  spare = 6 * Storage.bins(n) - n
  unless spare in 0..5, do: raise("wrong capacity for #{n} objects")
end

:ok = Hegel.test!(property, seed: 7, test_cases: 64, print_blob: false)
IO.puts("64 orders passed")
```

```sh
mix run bins.exs
```

Expect `64 orders passed`. Change `n + 5` to `n + 6` and rerun. An empty order now takes a bin with six unused spaces. Restore `n + 5`.

## What could still pass?

The law tests a fixed bin size. For adjustable bins, generate capacity first, then test one item below, at and above a multiple of that capacity. This catches a leftover hard-coded six.

## Repeat a failure

Leave the failing edit in place and rerun `mix run bins.exs` with seed `7` and 64 cases. To save the reduced example, change `print_blob: false` to `print_blob: true`. Replace the `Hegel.test!` line with `Hegel.replay_blob!(property, saved)` after binding `saved` to the printed string. Replay takes no seed. It raises `Hegel.Failure` again if the bug remains and returns `:ok` after the fix. There is no automatic example database.
