-module(hegel_shrink).
-export([rank/1,schedule/2,integer/4,integer/5,pair/3,search/1,minimize/3,bisect_lower/3,stable/2]).
-import(hegel_stream,[width/1]).

%% Search in signed distances from the closest in-bounds value to zero.
integer(L,H,X,Test) -> integer(L,H,X,Test,fun() -> ok end).

integer(L,H,X,Test,Deletion) ->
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
        schedule([fun() -> Reduce(0) end,Deletion,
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

%% Fixed-size pairs have no continuation decisions. Compare candidates
%% lexicographically and cache observations separately from accepted moves.
-record(pair, {improvements = 0, best, checkpoint, changed = {false,false}, seen, high, test}).

pair(High,[A,B],Test) ->
    Initial = {A,B},
    R = make_ref(),
    put(R,#pair{best=Initial,checkpoint=Initial,seen=#{Initial => true},high=High,test=Test}),
    try
        [replace(R,I,0,inspect) || I <- [1,2], slot(R,I) =< 10],
        attempt(R,{0,0},reduce),
        sweep(R,false),
        tuple_to_list(best(R))
    after erase(R) end.

best(R) -> (get(R))#pair.best.
slot(R,I) -> element(I,best(R)).
replace(R,I,X,Mode) ->
    X == slot(R,I) orelse attempt(R,setelement(I,best(R),X),Mode).

attempt(R,{X,Y}=Candidate,Mode) ->
    #pair{best=Best,high=High,seen=Seen,test=Test}=S = get(R),
    Better = Candidate < Best,
    if S#pair.improvements >= 500; X < 0; Y < 0; X > High; Y > High; not Better andalso Mode == reduce -> false;
       true ->
        Eligible = Better andalso Mode /= inspect,
        Failed = case Seen of
            #{Candidate := Result} -> Result;
            _ -> Test([X,Y],Eligible)
        end,
        Cached = S#pair{seen=Seen#{Candidate => Failed}},
        case Eligible andalso Failed of
            false -> put(R,Cached), false;
            true ->
                {A,B} = S#pair.checkpoint, {F,G} = S#pair.changed,
                put(R,Cached#pair{improvements=S#pair.improvements+1,best=Candidate,changed={F orelse X /= A,G orelse Y /= B}}),
                true
        end
    end.

lower(R) ->
    {A,B} = best(R),
    search(fun(K) -> K =< min(A,B) andalso attempt(R,{A-K,B-K},reduce) end).

offset(R) ->
    case get(R) of
        #pair{best={A,B},changed={true,true}} when A > 0, B > 0 ->
            lower(R),
            put(R,(get(R))#pair{checkpoint=best(R),changed={false,false}});
        _ -> ok
    end.

duplicates(R) ->
    case best(R) of
        {A,A} when A > 0 ->
            attempt(R,{0,0},reduce),
            search(fun(K) -> X = A bsr K, attempt(R,{X,X},reduce) end),
            [search(fun(K) ->
                X = slot(R,1)-Step*K,
                attempt(R,{X,X},reduce)
            end) || Step <- [2,1]];
        _ -> ok
    end.

minimize_pair(R) ->
    stable(fun() -> best(R) end,fun() ->
        [begin
            Reduce = fun(X) -> replace(R,I,X,reduce) end,
            Mag = fun(X) ->
                Win = Reduce(X),
                case Win of true -> offset(R); false -> ok end,
                Win
            end,
            minimize(fun() -> slot(R,I) end,Mag,Reduce)
        end || I <- [1,2]]
    end).

%% Unlike search/1, an accepted lower candidate moves the upper bound.
bisect_lower(A,B,F) -> bisect(A,B,fun(M) -> not F(M) end).

redistribute(R) ->
    stable(fun() -> best(R) end,fun() ->
        {X,Y} = best(R),
        attempt(R,{0,X+Y},reduce) orelse
            bisect_lower(0,X,fun(M) -> attempt(R,{M,X+Y-M},reduce) end)
    end),
    lower(R),
    {A,B} = best(R),
    High = (get(R))#pair.high,
    [begin
        attempt(R,{V,B},reduce),
        case lists:any(fun(K) -> attempt(R,{V,B+K},reduce) end,[1,2,4]) of
            true -> ok;
            false ->
                [begin attempt(R,{V,K-1},reduce), attempt(R,{V,K},reduce) end ||
                    K <- [1,2,4,8,16,32,64,128], K =< High],
                attempt(R,{V,High},reduce)
        end
    end || A > 0, V <- [0,A-1]].

sweep(R,Early) ->
    Original = best(R),
    Early andalso minimize_pair(R),
    stable(fun() -> best(R) end,fun() -> duplicates(R) end),
    Zero = fun() -> [replace(R,I,0,reduce) || I <- [1,2]] end,
    Zero(),
    {A,B} = best(R),
    attempt(R,{B,A},reduce) andalso Zero(),
    Tail = slot(R,2),
    #pair{improvements=N,seen=Seen,test=Test,high=High} = get(R),
    %% A truncated tape interrupts the second draw. A known prefix
    %% suppresses both attempts.
    case N >= 500 orelse lists:keymember(Tail,1,maps:keys(Seen)) of
        false -> Test([Tail],false), Test([Tail],false);
        true -> ok
    end,
    Before = best(R),
    (not Early) andalso minimize_pair(R),
    Promote = Before /= best(R),
    [bisect_lower(0,slot(R,I),fun(M) -> replace(R,I,M,reduce) end) || I <- [1,2]],
    offset(R),
    redistribute(R),
    [begin replace(R,I,slot(R,I)+1,probe), replace(R,I,High,probe) end || I <- [1,2]],
    [begin
        Anchor = slot(R,I),
        [begin replace(R,I,Anchor+D,probe), replace(R,I,Anchor-D,probe) end || D <- lists:seq(1,5)]
    end || I <- [1,2]],
    Original /= best(R) andalso sweep(R,Promote).
