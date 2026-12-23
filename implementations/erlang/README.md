# Erlang

<!-- manual:2 -->

A wire protocol stores an event code in a single byte. Test that the receiver can read every event code the sender can produce.

## Set up

Install Erlang/OTP 28 with `erl` and `erlc`. The examples use only OTP libraries. Start at the repository root.

```sh
cd implementations/erlang
mkdir -p ebin
erlc -I include -o ebin src/*.erl
```

## Write a property

Create `event_code.erl`.

```erlang
-module(event_code).
-export([run/0]).

run() ->
    RoundTrip = fun(TC) ->
        % The label identifies the byte in the failure report.
        Code = hegel:draw(TC, "code", hegel_gen:integer(0,255)),
        Packet = <<Code:8>>,
        <<Decoded:8>> = Packet,
        Code = Decoded
    end,
    ok = hegel:check(RoundTrip, #{seed => 17, test_cases => 64}),
    io:format("64 codes passed~n").
```

`hegel:draw/3` picks an integer from 0 through 255. The final match uses the already bound `Code`. A different decoded value raises a match error that Hegel can reduce.

## Run it

```sh
erlc -o ebin event_code.erl
erl -noshell -pa ebin -s event_code run -s init stop
```

The program prints `64 codes passed` and exits.

## See it fail

Replace `<<Code:8>>` with `<<0:1, Code:7>>` and rerun both commands. The packet still has eight bits, but code 128 loses its top bit and comes back as zero. Restore `<<Code:8>>` and recompile.

## Try it yourself

Extend the generator to `hegel_gen:integer(0,65535)` and use a 16-bit field at both ends. Try `16/little` in both patterns to change the byte order.

## Test a function

Create `frame.erl`. A frame starts with one byte giving the payload size. Test that the size written by `encode/1` matches the bytes that follow.

```erlang
-module(frame).
-export([run/0]).

encode(Data) ->
    <<(byte_size(Data)):8, Data/binary>>.

run() ->
    LengthMatches = fun(TC) ->
        % Draw the length first so the empty input is also reachable.
        N = hegel:draw(TC, "length", hegel_gen:integer(0,255)),
        Data = binary:copy(<<42>>, N),
        <<N:8, Data/binary>> = encode(Data)
    end,
    ok = hegel:check(LengthMatches, #{seed => 17, test_cases => 64}),
    io:format("64 frames passed~n").
```

```sh
erlc -o ebin frame.erl
erl -noshell -pa ebin -s frame run -s init stop
```

Expect `64 frames passed`. Replace `byte_size(Data)` with `byte_size(Data) + 1` and recompile. Even an empty payload now advertises one byte, so the match fails at length zero. Remove the extra byte from the calculation.

## What could still pass?

The payload contains only copies of 42. A reversed payload looks identical. Try two distinct bytes and check that decoding preserves their order as well as their count.

## Repeat a failure

Rerun the failing module with seed `17` and 64 cases. To isolate a counterexample, use `hegel:run/2` in place of `hegel:check/2` and match `#{failures := [#{blob := Blob}]}` instead of `ok`. Call `hegel:reproduce(LengthMatches, Blob)` in the same function. It raises the original error, or a stale reproduction error if the property now passes. There is no persistent example database.
