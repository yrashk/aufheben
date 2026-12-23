-module(hegel_gen).
-export([float/0,float/2,float/3,float/5]).
-export([binary/2, text/2, text/3, characters/1]).
-export([ip/0, ipv4/0, ipv4/2, ipv6/0, uuid/0, uuid/2]).
-export([boolean/0, boolean/1, integer/0, integer/2,
         dependent_integer/2, unique/3, permutation/1, subsequence/3, dict/4, shape/1,
         constant/1, sampled_from/1, one_of/1,
         frequency/1, list/1, list/3, list/4, binary_tree/3, tuple/1, map/1, bind/2, map/2,
         filter/2, custom/2, sample/2, run/2, format/2]).
-export_type([t/1]).

-record(gen, {run, format, shape = custom}).
-opaque t(A) :: #gen{run :: fun((term()) -> A), format :: fun((string(), list()) -> iodata())}.

float() -> float(-1.0e6,1.0e6).
float(L,H) when is_number(L), is_number(H), L =< H -> float(64,L,H).
float(W,L,H) -> labeled(floats,hegel_floats:generator(W,L,H)).
float(W,L,H,ExcludeMin,ExcludeMax) ->
    labeled(floats,hegel_floats:generator(W,L,H,ExcludeMin,ExcludeMax)).

binary(Min,Max) -> labeled(binary,hegel_sized:binary(Min,Max)).
text(Min,Max) -> text(Min,Max,undefined).
text(Min,Max,Alphabet) -> labeled(text,hegel_sized:text(Min,Max,Alphabet)).
characters(Opts) -> labeled(characters,hegel_sized:characters(Opts)).

ip() -> labeled(ip,fun hegel_addresses:ip/1).
ipv4() -> labeled(ipv4,fun hegel_addresses:ipv4/1).
ipv6() -> labeled(ipv6,fun hegel_addresses:ipv6/1).
ipv4({A,B,C,D},Prefix) when is_integer(Prefix), Prefix >= 0, Prefix =< 32 ->
    lists:all(fun(X) -> is_integer(X) andalso X >= 0 andalso X =< 255 end,[A,B,C,D])
        orelse error(badarg),
    <<Low:32>> = <<A,B,C,D>>,
    Mask = (1 bsl (32-Prefix))-1,
    Low band Mask == 0 orelse error(badarg),
    labeled(ipv4,fun(TC) -> hegel_addresses:ipv4(TC,Low,Low+Mask) end).

uuid() -> uuid(undefined,false).
uuid(Version,AllowNil)
  when Version == undefined, is_boolean(AllowNil);
       is_integer(Version), Version >= 1, Version =< 5, AllowNil == false ->
    labeled(uuid,fun(TC) -> hegel_addresses:uuid(TC,Version,AllowNil) end).

boolean() -> boolean(0.5).
boolean(P) when is_float(P), P >= 0.0, P =< 1.0 ->
    labeled(booleans,fun(TC) -> hegel:choice(TC, {boolean,P}) end).
integer() -> integer(-1000000, 1000000).
integer(Min, Max) when is_integer(Min), is_integer(Max), Min =< Max ->
    labeled(integers,fun(TC) -> hegel:choice(TC, {integer,Min,Max}) end).
dependent_integer(Min,Max) when is_integer(Min), is_integer(Max), Min =< Max ->
    labeled(integers,fun(TC) -> hegel:choice(TC,{dependent,Min,Max}) end).

%% Bounds are constraints, not generator identities. The list reducer
%% also needs the original limits, so its span retains both.
shape({list,_,_,_,Element}) -> {sequence,Element};
shape(Label) -> Label.

labeled(Label,Run) ->
    #gen{shape = shape(Label),format = fun fmt/2,
         run = fun(TC) -> hegel:span(TC,Label,fun() -> Run(TC) end) end}.
constant(Value) -> labeled(constant,fun(_TC) -> Value end).
sampled_from([_|_]=Values) ->
    labeled(sample,fun(TC) ->
        I = hegel:choice(TC,{integer,0,length(Values)-1}),
        lists:nth(I+1,Values)
    end).
one_of([]) -> error(badarg);
one_of(Generators) ->
    labeled({branch,[G#gen.shape || G <- Generators]},fun(TC) ->
        I = hegel:choice(TC,{integer,0,length(Generators)-1}),
        run(lists:nth(I+1,Generators),TC)
    end).
frequency(Weighted) when is_list(Weighted), Weighted =/= [] ->
    Total = lists:sum([Weight || {Weight, _} <- Weighted]),
    bind(integer(1, Total), fun(N) -> choose_weighted(N, Weighted) end).
list(Generator) -> list(Generator, 0, 16).
list(Generator, Min, Max) -> list(Generator,Min,Max,true).
list(Generator, Min, Max, Grouped) when is_integer(Min), is_integer(Max), Min >= 0, Min =< Max,
                                      is_boolean(Grouped) ->
    sequence(Generator,Min,Max,{list,Min,Max,Grouped,Generator#gen.shape},none).

unique(G,Min,Max) when is_integer(Min), is_integer(Max), Min >= 0, Min =< Max ->
    sequence(G,Min,Max,{unique,G#gen.shape},#{}).

sequence(G,Min,Max,Label,Seen) ->
    Bounds = bounds(Min,Max),
    labeled(Label,fun(TC) -> collect(TC,G,Bounds,0,[],Seen,0) end).

bounds(Min,Max) ->
    Gap = min(max(Min,5),(Max-Min)/2),
    {Min,Max,1 - 1/(2+Gap)}.

more(_TC,{Min,_,_},I,true) when I < Min -> throw(hegel_overrun);
more(_TC,{Max,Max,_},I,_) -> I < Max;
more(TC,{Min,Max,P},I,Stop) ->
    hegel:choice(TC,{continuation,P,I < Min,Stop orelse I >= Max}).

collect(TC,G,Bounds,I,Acc,Seen,Rejected) ->
    case more(TC,Bounds,I,Rejected > max(3,2*I)) of
        false -> lists:reverse(Acc);
        true ->
            X = run(G,TC),
            case Seen of
                none -> collect(TC,G,Bounds,I+1,[X|Acc],none,Rejected);
                #{X := _} -> collect(TC,G,Bounds,I,Acc,Seen,Rejected+1);
                _ -> collect(TC,G,Bounds,I+1,[X|Acc],Seen#{X => true},Rejected)
            end
    end.

permutation(Values) -> select(Values,length(Values),length(Values),permutation).
subsequence(Values,Min,Max) -> select(Values,Min,Max,subsequence).
dict(Keys,G,Min,Max) ->
    length(Keys) == length(lists:uniq(Keys)) orelse error(badarg),
    select(Keys,Min,Max,{dict,G}).

select(Xs,Min,Max,Kind) when is_integer(Min), is_integer(Max), Min >= 0, Min =< Max ->
    N = length(Xs),
    Min =< N orelse error(badarg),
    Bounds = bounds(Min,min(N,Max)),
    Label = case Kind of {dict,G} -> {dict,G#gen.shape}; _ -> Kind end,
    labeled(Label,fun(TC) ->
        Pairs = picks(TC,lists:enumerate(Xs),N,Bounds,Kind,0,[]),
        case Kind of
            {dict,_} -> maps:from_list(Pairs);
            permutation -> [X || {_,X} <- Pairs];
            subsequence -> [X || {_,X} <- lists:sort(Pairs)]
        end
    end).

%% Remove positions, even if values compare equal. Empty populations
%% finish immediately without another continuation choice.
picks(_,[],_,_,_,_,Acc) -> lists:reverse(Acc);
picks(TC,Left,N,Bounds,Kind,I,Acc) ->
    case more(TC,Bounds,I,false) of
        false -> lists:reverse(Acc);
        true ->
            Index = hegel:choice(TC,{integer,0,N-1}),
            {Before,[{_,X}=Selected|After]} = lists:split(Index,Left),
            Pair = case Kind of {dict,G} -> {X,run(G,TC)}; _ -> Selected end,
            picks(TC,Before ++ After,N-1,Bounds,Kind,I+1,[Pair|Acc])
    end.

%% Internal nodes are pairs. The leaf generator runs only after the
%% recursion has reserved a leaf from the current attempt's budget.
binary_tree(#gen{}=Leaf,Depth,Leaves)
  when is_integer(Depth), Depth >= 0, Depth =< 64,
       is_integer(Leaves), Leaves > 0, Leaves < 1 bsl 64 ->
    labeled(tree,fun(TC) -> hegel_tree:draw(TC,Leaf,Depth,Leaves) end).

tuple(Generators) when is_list(Generators) ->
    labeled({tuple,[G#gen.shape || G <- Generators]},
            fun(TC) -> list_to_tuple([run(G, TC) || G <- Generators]) end).
map(Fields) when is_map(Fields) ->
    custom(fun(TC) -> maps:map(fun(_K, G) -> run(G, TC) end, Fields) end, fun fmt/2).
map(Fun, Generator) when is_function(Fun, 1) ->
    labeled(mapped,fun(TC) -> Fun(run(Generator, TC)) end).
bind(Generator, Fun) when is_function(Fun, 1) ->
    custom(fun(TC) -> run(Fun(run(Generator, TC)), TC) end, fun fmt/2).
filter(Predicate, Generator) when is_function(Predicate, 1) ->
    labeled({filter,Generator#gen.shape},fun(TC) -> filter_loop(Predicate, Generator, TC, 3) end).
custom(Run, Formatter) when is_function(Run, 1), is_function(Formatter, 2) ->
    #gen{run = Run, format = Formatter}.
run(#gen{run = Run}, TC) -> Run(TC).
format(#gen{format = Formatter}, Value) -> Formatter("~tp", [Value]).
sample(Generator, Count) when is_integer(Count), Count > 0 ->
    hegel:run(fun(TC) -> hegel:note(TC, io_lib:format("~tp", [run(Generator, TC)])) end,
              #{test_cases => Count, database => disabled}).

filter_loop(_Predicate, _Generator, _TC, 0) -> throw(hegel_overrun);
filter_loop(Predicate, Generator, TC, Left) ->
    Value = hegel:span(TC,attempt,fun() -> run(Generator, TC) end),
    case Predicate(Value) of true -> Value; false -> filter_loop(Predicate, Generator, TC, Left - 1) end.
choose_weighted(N, [{Weight, Generator} | _]) when N =< Weight -> Generator;
choose_weighted(N, [{Weight, _} | Rest]) -> choose_weighted(N - Weight, Rest).
fmt(Format, Args) -> io_lib:format(Format, Args).
