%% Two draws in the same child. Distances use the shared origin nearest
%% zero, so even an offset larger than 2^128 stays exact throughout.
-module(hegel_clone_pair).
-export([reduce/4]).
-import(hegel_shrink,[rank/1,search/1,bisect_lower/3,minimize/3,schedule/2]).
-record(pair,{best,checkpoint,changed={false,false},seen,count=0,
              low,high,second,reflected,probe}).

reduce(#{value := A,constraints := #{min_value := L,max_value := H}},
       #{value := B,constraints := #{max_value := K}},Test,Visit) ->
    Origin = max(L,min(H,0)),
    Dir = if H < 0 -> -1; true -> 1 end,
    Encode = fun(Xs) -> [Origin+Dir*X || X <- Xs] end,
    Probe = fun(Xs,Eligible) -> Test(Encode(Xs),Eligible) end,
    Initial = {Dir*(A-Origin),Dir*(B-Origin)},
    Low = if H < 0 -> 0; true -> L-Origin end,
    High = if H < 0 -> H-L; true -> H-Origin end,
    Second = if L == 0 -> K; true -> High end,
    R = make_ref(),
    put(R,#pair{best=Initial,checkpoint=Initial,seen=#{Initial => true},
                low=Low,high=High,second=Second,reflected=H<0,probe=Probe}),
    try
        Best = Visit(Initial,fun(_) -> passes(R), best(R) end),
        Encode(tuple_to_list(Best))
    after erase(R) end.

best(R) -> (get(R))#pair.best.
slot(R,I) -> element(I,best(R)).
limit(#pair{high=H},1) -> H;
limit(#pair{second=K},2) -> K.
sign(X) when X < 0 -> -1;
sign(_) -> 1.

%% A tape can be simpler even when its sum increases. Compare positions
%% lexicographically in the signed order, then run the full property.
attempt(R,{X,Y}=Candidate,Mode) ->
    #pair{best={A,B},low=L,high=H,second=K,seen=Seen,probe=Probe,count=N}=S = get(R),
    Lower = if X == A -> rank(Y) < rank(B); true -> rank(X) < rank(A) end,
    if N >= 500; X < L; X > H; Y < L; Y > K; not Lower andalso Mode == reduce -> false;
       true ->
        Failed = case Seen of
            #{Candidate := Known} when Mode /= continuation -> Known;
            _ -> Probe([X,Y],Lower)
        end,
        Next = S#pair{seen=Seen#{Candidate => Failed}},
        case Lower andalso Failed of
            false -> put(R,Next),false;
            true ->
                {F,G} = S#pair.changed,
                {U,V} = S#pair.checkpoint,
                put(R,Next#pair{best=Candidate,count=N+1,changed={F orelse X /= U,G orelse Y /= V}}),
                true
        end
    end.

pair(R,X,Y) -> attempt(R,{X,Y},reduce).
replace(R,I,X) -> slot(R,I) == X orelse attempt(R,setelement(I,best(R),X),reduce).

%% Alternate signs until one side of the interval is exhausted.
index(#pair{low=L,high=H},X) ->
    Both = min(-L,H),
    if abs(X) =< Both -> rank(X); true -> abs(X)+Both end.
value(#pair{low=L,high=H},I) ->
    Both = min(-L,H),
    if I =< 2*Both, I rem 2 == 1 -> (I+1) div 2;
       I =< 2*Both -> -(I div 2);
       L == 0; H > -L -> I-Both;
       true -> Both-I
    end.
probe(R,I,J) ->
    S = get(R),
    J >= 0 andalso J =< limit(S,I)-S#pair.low andalso
        attempt(R,setelement(I,best(R),value(S,J)),probe).

offset(R) ->
    case get(R) of
        #pair{best={X,Y},changed={true,true},low=L} when X /= 0, Y /= 0 ->
            [search(fun(K) ->
                K =< min(abs(X),abs(Y)) andalso
                    pair(R,D*(X-sign(X)*K),D*(Y-sign(Y)*K))
             end) || D <- [1,-1], D == 1 orelse L < 0],
            put(R,(get(R))#pair{checkpoint=best(R),changed={false,false}});
        _ -> ok
    end.

duplicates(R) ->
    case best(R) of
        {A,A} when A /= 0 ->
            pair(R,0,0),
            X = slot(R,1),
            D = sign(X),
            search(fun(K) -> V = D*(abs(X) bsr K), pair(R,V,V) end),
            [search(fun(K) -> V = slot(R,1)-D*K*Step, pair(R,V,V) end)
             || Step <- [2,1], slot(R,1) /= 0];
        _ -> ok
    end.
trivial(R) -> replace(R,1,0), replace(R,2,0).

reorder(R) ->
    #pair{best={X,Y},second=K} = get(R),
    case rank(Y) < rank(X) of
        false -> ok;
        true when X =< K -> pair(R,Y,X);
        true ->
            %% Both primitive and generator spans can make this proposal.
            Repair = {Y,min(1,K)},
            attempt(R,Repair,continuation) orelse attempt(R,Repair,continuation)
    end.

deletions(R) ->
    #pair{best={X,Y},high=H,probe=Probe} = get(R),
    Tail = if Y > H -> min(1,H); true -> Y end,
    Probe([],false), Probe([Tail],false), Probe([X],false),
    [Probe(if W == 1 -> [Tail]; true -> [] end,false) || W <- lists:seq(8,1,-1)].

individual(R,I) ->
    Mag = fun(V) ->
        Won = replace(R,I,V) orelse (V > 0 andalso replace(R,I,-V)),
        Won andalso offset(R),
        Won
    end,
    minimize(fun() -> slot(R,I) end,Mag,fun(V) -> replace(R,I,V) end).

bisect(R) ->
    case (get(R))#pair.reflected of
        true -> ok;
        false -> [bisect_lower(0,slot(R,I),fun(V) -> replace(R,I,V) end) || I <- [1,2]]
    end.

%% Preserve the sum while moving as much as possible to the second slot.
transfer(R) ->
    {X,Y} = best(R),
    X == 0 orelse pair(R,0,X+Y) orelse
        bisect_lower(0,abs(X),fun(M) -> V = sign(X)*M, pair(R,V,X+Y-V) end).
together(R) ->
    {X,Y} = best(R),
    search(fun(K) -> K =< abs(X) andalso pair(R,X-sign(X)*K,Y-sign(X)*K) end).

bump(R) ->
    #pair{best={X,Y},low=L,second=K}=S = get(R),
    J = index(S,X),
    X < 0 andalso pair(R,-X,-Y),
    As = if J == 0 -> []; J == 1 -> [0]; true -> [0,value(S,J-1)] end,
    Limit = K-L,
    [begin
        pair(R,A,Y), pair(R,A,0),
        case lists:any(fun(D) ->
            B = index(S,Y)+D, B =< Limit andalso pair(R,A,value(S,B))
        end,[1,2,4]) of
            true -> ok;
            false ->
                [begin pair(R,A,value(S,I-1)),pair(R,A,value(S,I)) end ||
                    I <- [1,2,4,8,16,32,64,128], I =< Limit],
                pair(R,A,value(S,Limit))
        end
    end || A <- As].

passes(R) ->
    Get = fun() -> best(R) end,
    schedule([
        fun() -> duplicates(R) end,
        fun() -> trivial(R) end,
        {once,fun() -> reorder(R) end},
        {once,fun() -> deletions(R) end},
        {once,fun() -> pair(R,0,0),hegel_shrink:stable(Get,fun() -> trivial(R) end) end},
        {once,fun() ->
            [begin replace(R,I,0), slot(R,I) < 0 andalso replace(R,I,-slot(R,I)) end || I <- [1,2]]
        end},
        fun() -> individual(R,1),individual(R,2) end,
        fun() -> bisect(R) end,
        {once,fun() -> offset(R) end},
        fun() -> transfer(R) end,
        {once,fun() -> together(R) end},
        {once,fun() -> bump(R) end},
        {once,fun() ->
            S = get(R),
            [begin probe(R,I,index(S,slot(R,I))+1), probe(R,I,limit(S,I)-S#pair.low) end
             || I <- [1,2]]
        end},
        {once,fun() ->
            [begin
                J = index(get(R),slot(R,I)),
                [begin probe(R,I,J+D),probe(R,I,J-D) end || D <- lists:seq(1,5)]
             end || I <- [1,2]]
        end}
    ],Get).
