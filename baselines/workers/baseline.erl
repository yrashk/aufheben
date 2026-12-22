-module(baseline).
-export([main/0]).

main() ->
    emit(#{core => hegel_native:version(), runtime => list_to_binary(erlang:system_info(otp_release))}),
    loop().

emit(X) -> io:put_chars([json:encode(X), <<"\n">>]).

loop() ->
    case io:get_line("") of
        eof -> ok;
        Line ->
            try emit(check(json:decode(iolist_to_binary(Line))))
            catch error:E -> emit(#{error => fmt(E)})
            end,
            loop()
    end.

fmt(X) when is_binary(X) -> X;
fmt(X) -> iolist_to_binary(io_lib:format("~p", [X])).

draws(TC, P) ->
    Draw = fun(G) -> hegel:draw(TC, G) end,
    Int = fun() -> hegel_gen:integer(maps:get(<<"lo">>, P), maps:get(<<"hi">>, P)) end,
    case maps:get(<<"kind">>, P) of
        <<"boolean">> -> [Draw(hegel_gen:boolean())];
        <<"weighted">> -> [Draw(hegel_gen:boolean(float(maps:get(<<"p">>, P))))];
        <<"integer">> -> [Draw(Int())];
        <<"affine">> ->
            Map = fun(X) -> X * maps:get(<<"scale">>, P) + maps:get(<<"offset">>, P) end,
            [Draw(hegel_gen:map(Map, Int()))];
        <<"dependent">> ->
            A = Draw(Int()), B = Draw(Int()),
            [A, B, Draw(hegel_gen:integer(min(A,B), max(A,B)))];
        <<"list">> ->
            [Draw(hegel_gen:list(Int(), maps:get(<<"minimum">>, P), maps:get(<<"maximum">>, P)))]
    end.

body(TC, P) ->
    Previous = get(trace),
    put(trace, [#{draws => [], verdict => interrupted} | Previous]),
    Values = draws(TC, P),
    X = case Values of [L] when is_list(L) -> lists:sum(L); [A|_] -> A end,
    Reject = (maps:get(<<"even_only">>, P, false) andalso X rem 2 =/= 0) orelse
             (maps:is_key(<<"multiple_of">>, P) andalso X rem maps:get(<<"multiple_of">>, P) =/= 0),
    Fail = maps:is_key(<<"fail_at">>, P) andalso X >= maps:get(<<"fail_at">>, P)
           andalso X =< maps:get(<<"fail_through">>, P, X),
    Verdict = if Reject -> reject; Fail -> fail; true -> pass end,
    put(trace, [#{draws => Values, verdict => Verdict} | Previous]),
    case Verdict of reject -> hegel:assume(false); fail -> error(counterexample); pass -> ok end.

check(#{<<"program">> := P, <<"seed">> := Seed, <<"budget">> := Budget} = Request) ->
    put(trace, []),
    Property = fun(TC) -> body(TC, P) end,
    Options = #{test_cases => Budget, seed => Seed, database => disabled,
                derandomize => false, report_multiple_failures => false, print_blob => false},
    Status = case maps:find(<<"blob">>, Request) of
        {ok, Blob} ->
            try hegel:reproduce(Property, Blob, Options) of _ -> pass
            catch error:counterexample -> fail end;
        error ->
            case hegel:run(Property, Options) of
                #{status := passed} -> pass;
                #{status := failed, failures := [#{reason := counterexample}]} -> fail;
                #{status := error, error := Reason} ->
                    case binary:match(fmt(Reason), <<"FilterTooMuch">>) of
                        nomatch -> error(Reason);
                        _ -> health_check
                    end;
                Other -> error(Other)
            end
    end,
    #{status => Status, trace => lists:reverse(erase(trace))}.
