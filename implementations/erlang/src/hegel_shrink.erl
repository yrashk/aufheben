-module(hegel_shrink).
-export([integer/4]).
-import(hegel_stream,[width/1]).

%% Search in signed distances from the closest in-bounds value to zero.
integer(L,H,X,Test) ->
    Origin = max(L,min(H,0)),
    {Sign,Low,High} = if H < 0 -> {-1,0,H-L}; true -> {1,L-Origin,H-Origin} end,
    Start = Sign*(X-Origin),
    R = make_ref(), put(R,{Start,#{Start => true}}),
    Get = fun() -> element(1,get(R)) end,
    Try = fun(Y,Probe) ->
        {Best,Seen} = get(R),
        Lower = rank(Y) < rank(Best),
        if Y == Best -> true;
           Y < Low; Y > High; not Lower andalso not Probe -> false;
           true ->
            Fails = case Seen of
                #{Y := Failed} -> Failed;
                _ -> Test(Origin+Sign*Y,Lower)
            end,
            Win = Lower andalso Fails,
            put(R,{if Win -> Y; true -> Best end,Seen#{Y => Fails}}),
            Win
        end
    end,
    Reduce = fun(Y) -> Try(Y,false) end,
    Mag = fun(Y) -> Reduce(Y) orelse (Y > 0 andalso Reduce(-Y)) end,
    Neighbor = fun(A,D) ->
        Pair = min(-Low,High),
        J = D + if abs(A) =< Pair -> rank(A); true -> abs(A)+Pair end,
        J >= 0 andalso J =< High-Low andalso
            Try(if J > 2*Pair, High > -Low -> J-Pair;
                   J > 2*Pair -> Pair-J;
                   J rem 2 == 1 -> J div 2+1;
                   true -> -(J div 2) end,true)
    end,
    Binary = fun() -> Sign > 0 andalso bisect(0,Get(),fun(M) -> not Reduce(M) end) end,
    try
        schedule([fun() -> Reduce(0) end,
                  fun() -> Get() < 0 andalso Reduce(-Get()) end,
                  fun() -> minimize(Get,Mag,Reduce) end,
                  Binary,
                  fun() ->
                      Before = Get(), Binary(),
                      {Best,Seen} = get(R),
                      Y = if Best > 0 -> Best-1; true -> Best+1 end,
                      case Before == Best andalso Best /= 0 andalso not is_map_key(Y,Seen) of
                          true -> put(R,{Best,Seen#{Y => Test(Origin+Sign*Y,false)}});
                          false -> ok
                      end
                  end,
                  fun() -> Neighbor(Get(),1), Try(if High > -Low -> High; true -> Low end,true) end,
                  {once,fun() ->
                      A = Get(),
                      [begin Neighbor(A,D), Neighbor(A,-D) end || D <- lists:seq(1,5)]
                  end}],Get),
        Origin+Sign*Get()
    after erase(R) end.

rank(X) when X > 0 -> 2*X-1;
rank(X) -> -2*X.
schedule(Passes,Get) ->
    {Wins,Idle} = lists:partition(fun(P) ->
        Before = Get(),
        case P of {once,F} -> F(); _ -> stable(Get,P) end,
        Before /= Get()
    end,Passes),
    case Wins of [] -> ok; _ -> schedule(Wins++Idle,Get) end.
stable(Get,F) ->
    Before = Get(), F(), Before /= Get() andalso stable(Get,F).
bisect(A,B,F) when B-A > 1 ->
    M = A+(B-A) div 2,
    case F(M) of true -> bisect(M,B,F); false -> bisect(A,M,F) end;
bisect(_,_,_) -> ok.
search(F) -> search(F,1).
search(F,K) ->
    case F(K) of
        true -> search(F,if K < 5 -> K+1; true -> K*2 end);
        false when K > 5 -> bisect(K div 2,K,F);
        false -> ok
    end.

minimize(Get,Mag,Reduce) ->
    Size = fun() -> abs(Get()) end,
    Mag(0), Mag(1),
    A = Size(), Bits = width(A),
    search(fun(K) -> K < Bits andalso Mag(A band ((1 bsl (Bits-K))-1)) end),
    B = Size(),
    width(B) > 8 andalso begin Mag(B bsr (width(B)-8)), Mag(B band 255) end,
    stable(Size,fun() ->
        X = Size(),
        X > 0 andalso begin
            search(fun(K) -> K < 128 andalso Mag(X bsr K) end),
            [Mag(Size() div D) || D <- [3,5,7,10], Size() >= D],
            factors(Size(),2,Size,Mag),
            [Mag(P) || D <- [10,2], N <- [Size()], N > 0,
                       P <- [N div strip(N,D)], P > 1, P < N],
            [begin
                Base = Size(),
                search(fun(K) -> Step*K =< Base andalso Mag(Base-Step*K) end)
             end || Step <- [2,1]]
        end
    end),
    Len = width(Size()),
    Len > 8 andalso probe(Get(),Len,2,1,Reduce).
strip(N,D) when N > 0, N rem D == 0 -> strip(N div D,D);
strip(N,_) -> N.
factors(N,D,Size,Mag) when D > 1000; D*D > N -> N > 7 andalso Mag(Size() div N);
factors(N,D,Size,Mag) ->
    Q = strip(N,D),
    Q < N andalso D > 7 andalso Mag(Size() div D),
    factors(Q,D+1,Size,Mag).
probe(X,Bits,K,Step,F) ->
    K < Bits andalso not F(X div (1 bsl (Bits-K))) andalso begin
        Next = if K >= 8, K band (K-1) == 0 -> K div 2; true -> Step end,
        probe(X,Bits,K+Next,Next,F)
    end.
