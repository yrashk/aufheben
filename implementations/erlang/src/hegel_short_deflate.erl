%% Short V1 bodies follow miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951.
-module(hegel_short_deflate).
-export([pack/1]).
-define(LENGTHS,[3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258]).
-define(DISTANCES,[1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145]).
-define(ORDER,[16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15]).

pack(B) when byte_size(B)>8192 -> zlib:compress(B);
pack(B) ->
    Items = tokens(B,chain(B,1,#{},#{}),0),
    {Header,Lit,Dist} = header(byte_size(B),Items),
    LC = codes(Lit),
    DC = codes(Dist),
    Bits = list_to_bitstring([Header|[item(T,LC,DC) || T <- Items]]),
    Pad = (-bit_size(Bits)) band 7,
    Body = << <<(reverse(X,8)):8>> || <<X>> <= <<Bits/bitstring,0:Pad>> >>,
    <<120,156,Body/binary,(erlang:adler32(B)):32>>.

reverse(X,N) -> lists:foldl(fun(I,A) -> 2*A+((X bsr I) band 1) end,0,lists:seq(0,N-1)).
little(X,N) -> <<(reverse(X,N)):N>>.
slot(X,Table) -> length(lists:takewhile(fun(V) -> V=<X end,Table))-1.

chain(B,I,_,Links) when I+2 >= byte_size(B) -> Links;
chain(B,I,Heads,Links) ->
    Key = ((binary:at(B,I) bsl 10) bxor (binary:at(B,I+1) bsl 5) bxor binary:at(B,I+2)) band 32767,
    chain(B,I+1,Heads#{Key => I},Links#{I => maps:get(Key,Heads,0)}).

longest(B,Links,I,Start) ->
    Limit = min(258,byte_size(B)-I),
    Groups = if Start < 32 -> 43; true -> 11 end,
    probe(B,Links,I,I,Limit,Groups,3,Start,0).

%% Each probe group ends on a two-byte suffix hit or three misses.
probe(_,_,_,_,Limit,Groups,_,N,D) when N >= Limit; Groups == 0 -> {N,D};
probe(B,Links,I,J,Limit,Groups,Left,N,D) ->
    case maps:get(J,Links,0) of
        0 -> {N,D};
        P ->
            case binary:part(B,I+N-1,2) == binary:part(B,P+N-1,2) of
                true ->
                    K = binary:longest_common_prefix([binary:part(B,I,Limit),binary:part(B,P,Limit)]),
                    Dist = if K > N -> I-P; true -> D end,
                    probe(B,Links,I,P,Limit,Groups-1,3,max(N,K),Dist);
                false when Left == 1 -> probe(B,Links,I,P,Limit,Groups-1,3,N,D);
                false -> probe(B,Links,I,P,Limit,Groups,Left-1,N,D)
            end
    end.

tokens(B,_,I) when I == byte_size(B) -> [{256,0,0}];
tokens(B,Links,I) -> token(B,Links,I,longest(B,Links,I,2)).

token(B,Links,I,{_,0}) -> [{binary:at(B,I),0,0}|tokens(B,Links,I+1)];
token(B,Links,I,{N,D}) ->
    case N < 128 andalso longest(B,Links,I+1,N) of
        {_,Offset}=Next when Offset > 0 ->
            [{binary:at(B,I),0,0}|token(B,Links,I+1,Next)];
        _ -> [{257+slot(N,?LENGTHS),N,D}|tokens(B,Links,I+N)]
    end.

widths(Symbols,Min) -> widths(Symbols,Min,15).
widths(Symbols,Min,Limit) ->
    Counts = lists:foldl(fun(V,M) -> maps:update_with(V,fun(X)->X+1 end,1,M) end,#{},Symbols),
    Size = max(Min,1+lists:max([0|Symbols])),
    Queue = lists:sort([{W,V,[V]} || {V,W} <- maps:to_list(Counts)]),
    Sizes = limit_widths(merge(Queue,Size,#{}),Queue,Limit),
    [maps:get(I,Sizes,0) || I <- lists:seq(0,Size-1)].

%% miniz_oxide enforce_max_code_size. Count deepest slots after clamping,
%% then assign long codes to low frequencies, breaking ties by symbol.
limit_widths(Sizes,Queue,Limit) ->
    Widths = maps:values(Sizes),
    case lists:any(fun(W) -> W > Limit end, Widths) of
        false -> Sizes;
        true ->
            Counts = lists:foldl(fun(W,C) ->
                maps:update_with(min(W,Limit),fun(N)->N+1 end,1,C)
            end, #{}, Widths),
            Slots = lists:sum([N bsl (Limit-W) || {W,N} <- maps:to_list(Counts)]),
            Balanced = redistribute(Counts,Limit,Slots-(1 bsl Limit)),
            Depths = lists:append([lists:duplicate(maps:get(W,Balanced,0),W)
                                   || W <- lists:seq(Limit,1,-1)]),
            maps:from_list(lists:zip([V || {_,V,_} <- Queue],Depths))
    end.

redistribute(Counts,_,0) -> Counts;
redistribute(Counts,Limit,Extra) ->
    %% Delete an excess leaf and split the deepest available shorter leaf.
    W = lists:max([I || {I,N} <- maps:to_list(Counts), I < Limit, N > 0]),
    C = Counts#{Limit := maps:get(Limit,Counts)-1, W := maps:get(W,Counts)-1},
    redistribute(maps:update_with(W+1,fun(N)->N+2 end,2,C),Limit,Extra-1).

merge([],_,M) -> M;
merge([{_,_,[V]}],_,M) -> M#{V=>1};
merge([_],_,M) -> M;
merge([{A,_,X},{B,_,Y}|Rest],Serial,M) ->
    Leaves = X++Y,
    Next = lists:foldl(fun(V,Acc) -> maps:update_with(V,fun(N)->N+1 end,1,Acc) end,M,Leaves),
    merge(lists:sort([{A+B,Serial,Leaves}|Rest]),Serial+1,Next).

codes(Sizes) ->
    Ordered = lists:sort([{W,I} || {I,W} <- lists:enumerate(0,Sizes), W>0]),
    {_,_,Table} = lists:foldl(fun({W,I},{Prev,Next,Acc}) ->
        Code = Next bsl (W-Prev),
        {W,Code+1,Acc#{I=><<Code:W>>}}
    end,{0,0,#{}},Ordered),
    Table.

runs([]) -> [];
runs([W|Rest]) ->
    {Same,Tail} = lists:splitwith(fun(X)->X==W end,Rest),
    N = length(Same),
    Group = if W==0 -> repeat(0,N+1); true -> [{W,0,0}|repeat(W,N)] end,
    Group++runs(Tail).
repeat(W,N) when N<3 -> lists:duplicate(N,{W,0,0});
repeat(0,N) when N=<10 -> [{17,N-3,3}];
repeat(0,N) -> K=min(138,N), [{18,K-11,7}|repeat(0,N-K)];
repeat(W,N) -> K=min(6,N), [{16,K-3,2}|repeat(W,N-K)].

header(Size,_) when Size<48 ->
    {little(3,3),lists:duplicate(144,8)++lists:duplicate(112,9)++
                 lists:duplicate(24,7)++lists:duplicate(8,8),lists:duplicate(32,5)};
header(_,Items) ->
    L = widths([V || {V,_,_} <- Items],257),
    D = widths([slot(X,?DISTANCES) || {_,_,X} <- Items,X>0],1),
    Runs = runs(L++D),
    Sizes = widths([V || {V,_,_} <- Runs],19,7),
    Table = codes(Sizes),
    Ordered = [lists:nth(I+1,Sizes) || I <- ?ORDER],
    N = lists:max([4|[I || {I,W} <- lists:enumerate(Ordered),W>0]]),
    {[little(5,3),little(length(L)-257,5),little(length(D)-1,5),little(N-4,4),
      [little(W,3) || W <- lists:sublist(Ordered,N)],
      [[maps:get(V,Table),little(X,W)] || {V,X,W} <- Runs]],L,D}.

item({V,_,0},Lit,_) -> maps:get(V,Lit);
item({V,N,D},Lit,Dist) ->
    I=V-257, J=slot(D,?DISTANCES),
    [maps:get(V,Lit),little(N-lists:nth(I+1,?LENGTHS),if I == 28 -> 0; true -> max(0,I div 4-1) end),
     maps:get(J,Dist),little(D-lists:nth(J+1,?DISTANCES),max(0,J div 2-1))].
