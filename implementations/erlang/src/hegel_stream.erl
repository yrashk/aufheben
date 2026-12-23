-module(hegel_stream).
-export([between/3,float_weights/1]).
-export([word/1,unit/1,pick/2,index/2]).
-export([root/1,clone/2,copy_pair/3,child/2,close/1,coin/2,tree_target/2,continue_list/2,integer/3,width/1]).
-define(M,16#ffffffffffffffff).
-define(EDGE,0.4544300216602538).
-define(BETA,0.09113995667949251).
-define(ALPHA,1.5128493557095921).
-define(RIGHT,0.6996197804195076).

root(Seed) ->
    list_to_tuple([mix((Seed + I*16#9e3779b97f4a7c15) band ?M) || I <- lists:seq(1,4)]).
mix(X) ->
    Y = ((X bxor (X bsr 30))*16#bf58476d1ce4e5b9) band ?M,
    Z = ((Y bxor (Y bsr 27))*16#94d049bb133111eb) band ?M,
    Z bxor (Z bsr 31).
rot(X,N) -> ((X bsl N) bor (X bsr (64-N))) band ?M.
next({A,B,C,D}) ->
    E = C bxor A, F = D bxor B,
    {(rot((A+D) band ?M,23)+A) band ?M,
     {A bxor F,B bxor E,E bxor ((B bsl 17) band ?M),rot(F,45)}}.

%% The parent advances by exactly four words regardless of callback length.
child(S,R) ->
    {Words,Parent} = lists:mapfoldl(fun(_,P) -> next(P) end,S,lists:seq(1,4)),
    put({?MODULE,R},list_to_tuple(Words)),
    W = [gamma(R,K) || K <- [0.08,0.8,0.12,2.2]],
    Total = lists:sum(W),
    %% Float mixture parameters are sampled even on integer-only paths.
    FW = [gamma(R,if I == 16 -> 4.0; I >= 9, I =< 13 -> 0.125; true -> 0.25 end)
     || I <- lists:seq(0,16)],
    Sum = lists:sum(FW), put({?MODULE,R,float},[X/Sum || X <- FW]),
    {{R,[X/Total || X <- W]},Parent}.
%% Fork four words, inheriting the sampled mixtures without resampling.
clone({Parent,Weights},Child) ->
    put({?MODULE,Child},list_to_tuple([word(Parent) || _ <- lists:seq(1,4)])),
    put({?MODULE,Child,float},float_weights(Parent)),
    {Child,Weights}.

float_weights(R) -> get({?MODULE,R,float}).
close(R) -> erase({?MODULE,R,float}),erase({?MODULE,R}).
word(R) ->
    {X,S} = next(get({?MODULE,R})), put({?MODULE,R},S), X.
unit(R) -> (word(R) bsr 11)/9007199254740992.
gamma(R,K) when K < 1 -> gamma(R,K+1)*math:pow(unit(R),1/K);
gamma(R,K) ->
    D = K-1/3,
    X = math:sqrt(-2*math:log(1-unit(R)))*math:cos(2*math:pi()*unit(R)),
    T = 1+1/math:sqrt(9*D)*X,
    if T =< 0 -> gamma(R,K);
       true ->
        V = T*T*T, U = unit(R),
        case U < 1-0.0331*X*X*X*X orelse U == 0 orelse
             math:log(U) < 0.5*X*X+D*(1-V+math:log(V)) of
            true -> D*V;
            false -> gamma(R,K)
        end
    end.
coin({R,_},P) -> word(R) < trunc(P*(1 bsl 64)).

%% Multiply a full word by the interval size. The low half can require
%% another word to resolve the carry, even for narrow ranges.
tree_target(simple,_) -> 2;
tree_target({R,_},Max) -> between(R,2,Max).

between(R,Low,High) ->
    N = High-Low+1,
    X = word(R)*N,
    Y = if X band ?M > (1 bsl 64)-N -> X+((N*word(R)) bsr 64);
           true -> X end,
    Low+(Y bsr 64).

%% Collection continuation uses the low byte, not the boolean sampler.
continue_list({R,_},P) ->
    Cutoff = max(1,min(255,trunc(256*(1-P)))),
    (word(R) band 255) >= Cutoff.

copy_pair(Root, Nodes, Groups) ->
    R = make_ref(),
    put({?MODULE,R},Root),
    try
        Group = pick(R,Groups),
        First = pick(R,Group),
        Second = pick(R,lists:delete(First,Group)),
        {A,B} = min(First,Second),
        {C,D} = max(First,Second),
        %% Empty spans still participate in selection. Only disjoint,
        %% compatible spans consume a direction word.
        Result = case A < B andalso C < D andalso
                      maps:get(constraints,lists:nth(A,Nodes)) =:=
                      maps:get(constraints,lists:nth(C,Nodes)) of
            false -> none;
            true ->
                Xs = lists:map(fun hegel_tape:value/1,Nodes),
                case D =< B of
                    true -> lists:sublist(Xs,C-1) ++ lists:nthtail(A-1,Xs);
                    false ->
                        Copy = case word(R) bsr 63 of
                            1 -> lists:sublist(Xs,A,B-A);
                            0 -> lists:sublist(Xs,C,D-C)
                        end,
                        lists:sublist(Xs,A-1) ++ Copy ++ lists:sublist(Xs,B,C-B)
                            ++ Copy ++ lists:nthtail(D-1,Xs)
                end
        end,
        {Result,get({?MODULE,R})}
    after close(R) end.

pick(R,Pool) -> lists:nth(1+index(R,length(Pool)),Pool).
index(R,N) ->
    X = N*(word(R) bsr 32),
    Y = if X band 16#ffffffff > 16#100000000-N -> X+((N*(word(R) bsr 32)) bsr 32);
           true -> X end,
    Y bsr 32.

%% Cache only immutable distribution constants in the owning process.
pools() ->
    case get({?MODULE,pools}) of
        undefined ->
            Small = lists:seq(-8,8) ++
                lists:append([[X,X-1,-X,1-X] || I <- lists:seq(4,13), X <- [1 bsl I]]) ++
                lists:append([[-X,X-1] || I <- [15,31,63], X <- [1 bsl I]]),
            Big = [1 bsl I || I <- lists:seq(16,65)] ++
                [round(math:pow(10,I)) || I <- lists:seq(5,19)] ++
                [lists:foldl(fun erlang:'*'/2,1,lists:seq(1,I)) || I <- lists:seq(9,20)] ++
                [510510,6469693230,304250263527210,32589158477190044730],
            P = {lists:usort(Small),lists:usort([S*(N+D) || N <- Big,D <- [-1,0,1],S <- [-1,1]])},
            put({?MODULE,pools},P), P;
        P -> P
    end.

cdf(X) when abs(X) =< 256 -> ?EDGE+?BETA*((X+256)/512);
cdf(X) ->
    Z = math:log2(1+abs(X))/13,
    P = 0.5+(if X < 0 -> -0.5; true -> 0.5 end)*(Z/math:sqrt(2+Z*Z)),
    if X < 0 -> ?ALPHA*P; true -> ?EDGE+?BETA+?ALPHA*(P-?RIGHT) end.

%% SunPro positive-tail reduction, see LICENSE.expm1.
expm1(V) ->
    K = round(V*1.4426950408889634),
    Hi = V-K*0.6931471803691238, Lo = K*1.9082149292705877e-10,
    X = Hi-Lo, C = Hi-X-Lo, H = 0.5*X*X,
    Poly = lists:foldl(fun(A,Y) -> A+H*Y end,0.0,
        [-2.0109921818362437e-7,4.008217827329362e-6,-7.936507578674879e-5,
         0.0015873015872548146,-0.03333333333333313,1.0]),
    T = 3.0-Poly*0.5*X,
    E = X*(H*((Poly-T)/(6.0-X*T))-C)-C-H,
    Scale = math:pow(2,K),
    if K > 56 -> (X-E+1.0)*Scale-1.0;
       K < 20 -> (X-E+(1.0-1.0/Scale))*Scale;
       true -> (X-(E+1.0/Scale)+1.0)*Scale end.
sample(R,A,B) ->
    U = A+unit(R)*(B-A),
    if U > ?EDGE, U < ?EDGE+?BETA -> round(-256+512*((U-?EDGE)/?BETA));
       true ->
        P = if U =< ?EDGE -> U/?ALPHA; true -> ?RIGHT+(U-?EDGE-?BETA)/?ALPHA end,
        Y = 13*((2*P-1)/math:sqrt(2*P*(1-P))),
        round(expm1(abs(Y)*math:log(2)))*if Y < 0 -> -1; true -> 1 end
    end.

width(0) -> 0;
width(N) when N < 0 -> width(bnot N);
width(N) -> byte_size(integer_to_binary(N,2)).
product(R,N) -> (word(R)+(word(R) bsl 64))*N.
uniform(R,N) ->
    Size = 1 bsl 128, X = product(R,N),
    Y = if X rem Size > Size-N -> X+(product(R,N) bsr 128); true -> X end,
    Y bsr 128.
bytes(R,Bits,Room) ->
    V = lists:foldl(fun(I,A) -> A bor (((word(R) bsr 32) band 255) bsl I) end,
                    0,lists:seq(0,Bits-1,8)),
    N = V band ((1 bsl Bits)-1),
    if N =< Room -> N; true -> bytes(R,Bits,Room) end.
large(R,L,H) ->
    Center = min(H,max(L,0)), Left = Center-L, Right = H-Center, Span = max(Left,Right),
    Upper = cdf(min(Span,1.7976931348623157e308)+0.5),
    Bits = min(width(Span),width(sample(R,cdf(-0.5),Upper))),
    N = if Bits == 0 -> 0;
           true ->
            Floor = 1 bsl (Bits-1), Room = min(Floor-1,Span-Floor),
            Floor+bytes(R,width(Room),Room) end,
    case N =< Left andalso (N > Right orelse word(R) >= 1 bsl 63) of
        true -> Center-N; false -> Center+N
    end.

integer(_,L,L) -> L;
integer(simple,L,H) -> min(H,max(L,0));
integer({R,[A,B,C,_]},L,H) ->
    U = unit(R), Span = H-L, Big = max(width(L),width(H)) > 127,
    {Special,Diffuse} = pools(),
    Within = fun(X) -> L =< X andalso X =< H end,
    Small = lists:filter(Within,Special),
    Pool = if not Big, Span < 256 ->
                Xs = lists:usort([L,H]++Small++lists:filter(Within,Diffuse)),
                if U < min(0.5,0.01*length(Xs)) -> Xs; true -> [] end;
              U < A -> lists:uniq([L,H,L+1,H-1]);
              U < A+B, Small /= [] -> Small;
              U < A+B+C, Big ->
                lists:sort([X || I <- lists:seq(1,min(128,width(Span))),S <- [-1,1],
                                 X <- [S*(1 bsl I)],Within(X)]);
              U < A+B+C -> lists:filter(Within,Diffuse);
              true -> [] end,
    if Pool /= [] -> pick(R,Pool);
       Big -> large(R,L,H);
       true ->
        Lower = cdf(L-0.5), Upper = cdf(H+0.5),
        if Upper-Lower < 1.0e-13 -> L+uniform(R,Span+1);
           true -> min(H,max(L,sample(R,Lower,Upper))) end
    end.
