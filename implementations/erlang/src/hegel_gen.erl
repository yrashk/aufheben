-module(hegel_gen).
-export([boolean/0, boolean/1, integer/0, integer/2,
         constant/1, sampled_from/1, one_of/1,
         frequency/1, list/1, list/3, list/4, tuple/1, map/1, bind/2, map/2,
         filter/2, custom/2, sample/2, run/2, format/2]).
-export_type([t/1]).

-record(gen, {run, format}).
-opaque t(A) :: #gen{run :: fun((term()) -> A), format :: fun((string(), list()) -> iodata())}.

boolean() -> boolean(0.5).
boolean(P) when is_float(P), P >= 0.0, P =< 1.0 ->
    labeled(booleans,fun(TC) -> hegel:choice(TC, {boolean,P}) end).
integer() -> integer(-1000000, 1000000).
integer(Min, Max) when is_integer(Min), is_integer(Max), Min =< Max ->
    labeled(integers,fun(TC) -> hegel:choice(TC, {integer,Min,Max}) end).
labeled(Label,Run) ->
    custom(fun(TC) -> hegel:span(TC,Label,fun() -> Run(TC) end) end,fun fmt/2).
constant(Value) -> labeled(constant,fun(_TC) -> Value end).
sampled_from([_|_]=Values) ->
    labeled(sample,fun(TC) ->
        I = hegel:choice(TC,{integer,0,length(Values)-1}),
        lists:nth(I+1,Values)
    end).
one_of([]) -> error(badarg);
one_of(Generators) -> bind(integer(1, length(Generators)), fun(I) -> lists:nth(I, Generators) end).
frequency(Weighted) when is_list(Weighted), Weighted =/= [] ->
    Total = lists:sum([Weight || {Weight, _} <- Weighted]),
    bind(integer(1, Total), fun(N) -> choose_weighted(N, Weighted) end).
list(Generator) -> list(Generator, 0, 16).
list(Generator, Min, Max) -> list(Generator,Min,Max,true).
list(Generator, Min, Max, Grouped) when is_integer(Min), is_integer(Max), Min >= 0, Min =< Max,
                                      is_boolean(Grouped) ->
    Gap = min(max(Min,5),(Max-Min)/2),
    P = 1 - 1/(2+Gap),
    labeled({list,Min,Max,Grouped},fun(TC) -> collect(TC,Generator,Min,Max,P,0,[]) end).

collect(TC,G,Min,Max,P,I,Acc) ->
    More = case Min == Max of
        true -> I < Max;
        false -> hegel:choice(TC,{continuation,P,I < Min,I >= Max})
    end,
    case More of
        true -> collect(TC,G,Min,Max,P,I+1,[run(G,TC)|Acc]);
        false -> lists:reverse(Acc)
    end.

tuple(Generators) when is_list(Generators) ->
    custom(fun(TC) -> list_to_tuple([run(G, TC) || G <- Generators]) end, fun fmt/2).
map(Fields) when is_map(Fields) ->
    custom(fun(TC) -> maps:map(fun(_K, G) -> run(G, TC) end, Fields) end, fun fmt/2).
map(Fun, Generator) when is_function(Fun, 1) ->
    labeled(mapped,fun(TC) -> Fun(run(Generator, TC)) end).
bind(Generator, Fun) when is_function(Fun, 1) ->
    custom(fun(TC) -> run(Fun(run(Generator, TC)), TC) end, fun fmt/2).
filter(Predicate, Generator) when is_function(Predicate, 1) ->
    custom(fun(TC) -> filter_loop(Predicate, Generator, TC, 100) end, fun fmt/2).
custom(Run, Formatter) when is_function(Run, 1), is_function(Formatter, 2) ->
    #gen{run = Run, format = Formatter}.
run(#gen{run = Run}, TC) -> Run(TC).
format(#gen{format = Formatter}, Value) -> Formatter("~tp", [Value]).
sample(Generator, Count) when is_integer(Count), Count > 0 ->
    hegel:run(fun(TC) -> hegel:note(TC, io_lib:format("~tp", [run(Generator, TC)])) end,
              #{test_cases => Count, database => disabled}).

filter_loop(_Predicate, _Generator, _TC, 0) -> throw(hegel_reject);
filter_loop(Predicate, Generator, TC, Left) ->
    Value = run(Generator, TC),
    case Predicate(Value) of true -> Value; false -> filter_loop(Predicate, Generator, TC, Left - 1) end.
choose_weighted(N, [{Weight, Generator} | _]) when N =< Weight -> Generator;
choose_weighted(N, [{Weight, _} | Rest]) -> choose_weighted(N - Weight, Rest).
fmt(Format, Args) -> io_lib:format(Format, Args).
