-module(hegel_tests).
-include_lib("eunit/include/eunit.hrl").

passing_property_test() ->
    ?assertEqual(#{status => passed, failures => []},
        hegel:run(fun(TC) ->
            X = hegel:draw(TC, "x", hegel_gen:integer(-10, 10)),
            ?assert(is_integer(X))
        end, #{test_cases => 10, database => disabled})).

failure_is_structured_test() ->
    Result = hegel:run(fun(TC) ->
        X = hegel:draw(TC, "x", hegel_gen:integer(0, 100)),
        ?assert(X < 0)
    end, #{test_cases => 10, database => disabled, seed => 7}),
    ?assertMatch(#{status := failed, failures := [#{class := error, blob := _}]}, Result).

check_preserves_exception_test() ->
    ?assertException(error, original_failure,
        hegel:check(fun(TC) ->
            _ = hegel:draw(TC, "x", hegel_gen:integer(0, 10)),
            erlang:error(original_failure)
        end, #{test_cases => 5, database => disabled, seed => 9})).

%% A deliberately unstable property fails discovery and passes the engine's
%% replay. This exercises the real native Flaky error rather than mocking it.
flaky_run_preserves_discovery_test() ->
    Property = flaky_property(),
    Result = hegel:run(Property, #{test_cases => 10, database => disabled, seed => 7}),
    ?assertMatch(#{status := error, error := _,
                  failures := [#{class := error, reason := original_flaky_failure,
                                 stacktrace := [_ | _]} | _]}, Result),
    #{failures := Failures} = Result,
    ?assert(lists:all(fun(F) -> not maps:is_key(blob, F) andalso
                               not maps:is_key(output, F) end, Failures)).

flaky_check_preserves_native_and_beam_error_test() ->
    Property = flaky_property(),
    try hegel:check(Property, #{test_cases => 10, database => disabled, seed => 7}) of
        _ -> ?assert(false)
    catch
        error:{hegel_run_error, _NativeReason, [First | _]}:Stack ->
            ?assertMatch(#{class := error, reason := original_flaky_failure}, First),
            ?assertEqual(maps:get(stacktrace, First), Stack)
    end.

-spec flaky_property() -> fun((term()) -> ok).
flaky_property() ->
    Counter = atomics:new(1, []),
    fun(TC) ->
        _ = hegel:draw(TC, "value", hegel_gen:integer(0, 1000000)),
        case atomics:add_get(Counter, 1, 1) of
            1 -> erlang:error(original_flaky_failure);
            _ -> ok
        end
    end.

%% Without a `seed` option the engine keeps the profile's seed as
%% `HEGEL_SEED` adjusted it, so a run is reproducible from the environment.
%% The engine reads its environment once per VM, so each run is a fresh VM.
env_seed_reproduces_draws_test() ->
    First = child_draws("4242"),
    ?assertEqual(First, child_draws("4242")),
    ?assertNotEqual(First, child_draws("4243")).

child_draws(Seed) ->
    Erl = filename:join([code:root_dir(), "bin", "erl"]),
    Paths = lists:append([["-pa", P] || P <- code:get_path()]),
    Eval = "S = self(), #{status := passed} = hegel:run(fun(TC) -> "
           "S ! {draw, hegel:draw(TC, \"x\", hegel_gen:integer(0, 1 bsl 40))} end, "
           "#{test_cases => 20, database => disabled, derandomize => false}), "
           "F = fun G(A) -> receive {draw, V} -> G([V | A]) after 0 -> lists:reverse(A) end end, "
           "io:format(\"~w\", [F([])]), halt().",
    Port = open_port({spawn_executable, Erl},
                     [{args, ["-noshell" | Paths] ++ ["-eval", Eval]},
                      {env, [{"HEGEL_SEED", Seed}]}, exit_status, binary, stderr_to_stdout]),
    read_port(Port, <<>>).

read_port(Port, Acc) ->
    receive
        {Port, {data, Data}} -> read_port(Port, <<Acc/binary, Data/binary>>);
        {Port, {exit_status, 0}} -> Acc
    after 60000 -> error(child_timeout)
    end.
