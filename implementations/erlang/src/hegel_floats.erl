%% The VM has no non-finite floats. Keep those bit strings as {ieee,Bits}
%% on both sides of the public API. Use out-of-range integers for ordering
%% infinite endpoints internally, never as choice values.
-module(hegel_floats).
-export([generator/3,generator/5,bits/1,real/1]).
-import(hegel_stream,[index/2,pick/2,word/1,width/1,unit/1,between/3]).
-define(INF,(1 bsl 1024)).
-define(EXP,16#7ff0000000000000).
-define(SIGN,(1 bsl 63)).
-define(MASK,16#fffffffffffff).
-define(MAX,1.7976931348623157e308).
-record(d,{w,e,m,max,tiny,normal,lo,hi,snm,nan,inf}).

bits({ieee,N}) -> N;
bits(X) -> <<N:64>> = <<X:64/float>>, N.
real(N) ->
    case <<N:64>> of <<X:64/float>> -> X; _ -> {ieee,N} end.
raw(64,X) -> bits(X);
raw(32,X) -> <<N:32>> = <<X:32/float>>, N.
value(64,N) -> real(N);
value(32,N) ->
    case <<N:32>> of
        <<X:32/float>> -> X;
        _ -> {ieee,?EXP bor ((N bsr 31) bsl 63)}
    end.
wire(?INF) -> {ieee,?EXP};
wire(X) when X == -?INF -> {ieee,?SIGN bor ?EXP};
wire(X) -> X.
bound(undefined,F,_) -> F;
bound(X,_,W) ->
    V = float(X),
    V = value(W,raw(W,V)).
pow(K) -> real((K+1023) bsl 52).

%% Excluding zero skips both signs. Elsewhere the encoding advances in
%% opposite directions on the two sides of zero.
above(W,X) when is_float(X) ->
    N = if X == 0 -> 1; X < 0 -> raw(W,X)-1; true -> raw(W,X)+1 end,
    case value(W,N) of
        {ieee,_} -> error(badarg);
        V -> V
    end;
above(_,_) -> error(badarg).

generator(W,L,H) -> generator(W,L,H,false,false).
generator(W,L,H,ExcludeMin,ExcludeMax) when is_boolean(ExcludeMin), is_boolean(ExcludeMax) ->
    {E,M,Max} = case W of
        32 -> {127,23,value(32,16#7f7fffff)};
        64 -> {1023,52,?MAX}
    end,
    Normal = pow(1-E), Tiny = value(W,1),
    Low = bound(L,-?INF,W), High = bound(H,?INF,W),
    A = if ExcludeMin -> above(W,Low); true -> Low end,
    B = if ExcludeMax -> -above(W,-High); true -> High end,
    A =< B andalso not (A =:= +0.0 andalso B =:= -0.0) orelse error(badarg),
    Nan = A == -?INF andalso B == ?INF,
    Inf = A == -?INF orelse B == ?INF,
    S = if A < Normal, B > -Normal -> Tiny; true -> Normal end,
    D = #d{w=W,e=E,m=M,max=Max,tiny=Tiny,normal=Normal,lo=A,hi=B,snm=S,nan=Nan,inf=Inf},
    C = #{min_value => wire(A),max_value => wire(B),allow_nan => Nan,
          allow_infinity => Inf,smallest_nonzero_magnitude => S},
    fun(TC) ->
        V = hegel:choice(TC,{float,C,fun(R) -> sample(D,R) end,fun(X) -> valid(D,X) end}),
        project(D,V)
    end.

project(#d{w=32,max=Max,lo=A,hi=B},X) when is_float(X) ->
    case value(32,raw(32,X)) of
        {ieee,_} ->
            Low = max(A,-Max), High = min(B,Max),
            value(32,raw(32,Low+(High-Low)*((bits(X) band ?MASK)/?MASK)));
        V -> V
    end;
project(_,X) -> X.

valid(#d{nan=Nan}, {ieee,N}) when N band ?MASK /= 0 -> Nan;
valid(#d{lo=A}, {ieee,N}) when N band ?SIGN /= 0 -> A == -?INF;
valid(#d{hi=B}, {ieee,_}) -> B == ?INF;
valid(#d{lo=A,hi=B,snm=S},X) when is_float(X) ->
    A =< X andalso X =< B andalso
    if X =:= -0.0 -> A =/= +0.0;
       X =:= +0.0 -> B =/= -0.0;
       true -> abs(X) >= S end;
valid(_,_) -> false.

simplest(#d{lo=A,hi=B,snm=S}) ->
    if A > 0 -> positive(max(A,S),B);
       B < 0 -> -positive(max(-B,S),-A);
       B == 0 -> B;
       true -> 0.0 end.
positive(A,B) ->
    case ceil(A) of
        X when X =< B -> float(X);
        _ -> clear(bits(A),bits(B))
    end.
clear(A,B) when B band ?MASK /= 0, B band (B-1) >= A -> clear(A,B band (B-1));
clear(_,B) -> real(B).

flip(R) -> word(R) >= ?SIGN.
pool(D,R,Xs) ->
    case lists:uniq([X || X <- Xs,valid(D,X)]) of
        [] -> none;
        Ys -> pick(R,Ys)
    end.

signed(D,R,F) ->
    Negative = flip(R),
    case side(D,Negative,F) of none -> side(D,not Negative,F); X -> X end.
side(#d{lo=A,hi=B,snm=S},Negative,F) ->
    L = max(S,if Negative -> -B; true -> A end),
    H = min(?MAX,if Negative -> -A; true -> B end),
    if L > H -> none;
       true -> case F(L,H) of none -> none; X when Negative -> -X; X -> X end end.

band_sample(D,R,Low,High) ->
    signed(D,R,fun(A,B) ->
        L = bits(max(A,Low)), H = bits(min(B,High)),
        if L > H -> none;
           true ->
               Base = between(R,L bsr 52,H bsr 52) bsl 52,
               real(between(R,max(Base,L),min(Base+?MASK,H)))
        end
    end).
integer(#d{m=M}=D,R,Half) ->
    Shift = if Half -> 0.5; true -> 0.0 end,
    signed(D,R,fun(A,B) ->
        L = max(if Half -> 0; true -> 1 end,ceil(A-Shift)),
        H = min(if Half -> (1 bsl M)-1; true -> 1 bsl (M+1) end,floor(B-Shift)),
        if L > H -> none;
           true ->
               K = width(L)+index(R,width(H)-width(L)+1),
               between(R,max(L,(1 bsl K) bsr 1),min(H,(1 bsl K)-1))+Shift
        end
    end).
edge(#d{w=W,m=M,max=Max}=D,R,NearOne) ->
    signed(D,R,fun(A,B) ->
        L = raw(W,A), H = raw(W,min(B,Max)),
        if NearOne ->
               One = raw(W,1.0), Span = 1 bsl (M-1-index(R,M)),
               Sides = [{One,One+Span-1},{One-2*Span+1,One-1}],
               Order = case flip(R) of true -> lists:reverse(Sides); false -> Sides end,
               case [{max(L,X),min(H,Y)} || {X,Y} <- Order,max(L,X) =< min(H,Y)] of
                   [] -> none;
                   [{P,Q}|_] -> value(W,between(R,P,Q))
               end;
           true ->
               First = max(1,(L+(1 bsl M)-1) bsr M), Last = H bsr M,
               if First > Last -> none;
                  true ->
                      V = between(R,First,Last) bsl M,
                      value(W,case flip(R) andalso V > L of true -> V-1; false -> V end)
               end
        end
    end).
odd(R) -> 2*between(R,1,500)+1.
fraction(#d{lo=A,hi=B}=D,R) ->
    Decimal = flip(R),
    Q = if Decimal -> trunc(math:pow(10,1+index(R,8))); true -> odd(R) end,
    N = between(R,1,if Decimal -> 100*Q; true -> 300 end),
    P = case N rem (if Decimal -> 5; true -> Q end) of 0 -> N+1; _ -> N end,
    X = case flip(R) of true -> -P/Q; false -> P/Q end,
    case {valid(D,X),valid(D,-X)} of
        {true,_} -> X;
        {_,true} -> -X;
        _ when is_float(A), is_float(B) ->
            try
                Range = B-A, Den = odd(R),
                A+Range*(between(R,1,Den-1)/Den)
            catch error:badarith -> none end;
        _ -> none
    end.

next(#d{max=M},X) when X == -?INF -> -M;
next(#d{w=64},X) when X =:= -0.0 -> 0.0;
next(#d{tiny=T},X) when X == 0 -> T;
next(#d{w=W},X) ->
    case value(W,raw(W,X)+if X < 0 -> -1; true -> 1 end) of
        {ieee,_} -> ?INF;
        V -> V
    end.

category(0,#d{lo=A,hi=B}=D,R) ->
    pool(D,R,[wire(A),wire(B),wire(next(D,A)),wire(A+1),wire(B-1),wire(-next(D,-B))]);
category(1,#d{normal=N}=D,R) -> band_sample(D,R,N,real(bits(0.1)-1));
category(2,#d{tiny=T,normal=N}=D,R) -> band_sample(D,R,T,N-T);
category(3,D,R) -> edge(D,R,true);
category(I,D,R) when I == 4; I == 5 -> integer(D,R,I == 5);
category(6,#d{e=E,max=M}=D,R) -> band_sample(D,R,pow(E),M);
category(I,#d{e=E}=D,R) when I == 7; I == 8 ->
    K = if I == 7 -> (1+E) div 2; true -> (1-E) div 2 end,
    band_sample(D,R,pow(K-if I == 7 -> 1; true -> 2 end),real(bits(pow(K+1))-1));
category(9,#d{nan=true},R) ->
    Sign = word(R) band ?SIGN,
    Payload = case flip(R) of true -> 1 bsl 51; false -> between(R,1,?MASK) end,
    {ieee,Sign bor ?EXP bor Payload};
category(10,D,R) -> pool(D,R,[wire(?INF),wire(-?INF)]);
category(11,#d{max=M}=D,R) -> pool(D,R,[M,-M]);
category(12,#d{m=M}=D,R) -> L = pow(M+1), pool(D,R,[L,-L]);
category(13,D,R) -> pool(D,R,[0.0,-0.0]);
category(14,D,R) -> edge(D,R,false);
category(15,D,R) -> fraction(D,R);
category(_,_,_) -> none.

select([],_,_,_) -> 16;
select([W|Ws],U,Sum,I) ->
    if U < Sum+W -> I; true -> select(Ws,U,Sum+W,I+1) end.
sample(D,simple) -> simplest(D);
sample(#d{snm=S}=D,{R,_}) ->
    X = category(select(hegel_stream:float_weights(R),unit(R),0.0,0),D,R),
    case valid(D,X) of
        true -> X;
        false ->
            case flip(R) andalso band_sample(D,R,S,?MAX) of
                false -> linear(D,R);
                none -> linear(D,R);
                V -> V
            end
    end.
linear(#d{lo=A,hi=B}=D,R) ->
    T = unit(R),
    X = max(A,-?MAX)*(1-T)+min(B,?MAX)*T,
    case valid(D,X) of true -> X; false -> simplest(D) end.
