:- module(sampler, [seed/2, spawn/3, choose/4, rejection_limit/4]).
:- use_module(library(lists)).
:- use_module(library(apply)).

% The filter health check precedes the exhaustion limit on every path.
rejection_limit(Valid,Invalid,false,filtered) :- Valid<10, Invalid>=50, !.
rejection_limit(Valid,Invalid,_,Result) :-
    Invalid>458+100*Valid,
    ( Valid=0 -> Result=unsatisfiable ; Result=passed(Valid) ).

% SplitMix64 seeds xoshiro256++. Thread the state explicitly so even failed
% property clauses cannot leak random choices into the next callback.
mask(0xffffffffffffffff).

mix(S, I, W) :-
    mask(M),
    X is (S + I*0x9e3779b97f4a7c15) /\ M,
    Y is ((X xor (X>>30))*0xbf58476d1ce4e5b9) /\ M,
    Z is ((Y xor (Y>>27))*0x94d049bb133111eb) /\ M,
    W is Z xor (Z>>31).

seed(S, rng(A,B,C,D)) :-
    integer(S), mask(M), between(0, M, S),
    mix(S,1,A), mix(S,2,B), mix(S,3,C), mix(S,4,D).

rot(X,N,Y) :- mask(M), Y is ((X<<N) \/ (X>>(64-N))) /\ M.

word(W, rng(A,B,C,D), rng(P,Q,R,S)) :-
    mask(M), AD is (A+D) /\ M, rot(AD,23,T), W is (A+T) /\ M,
    E is C xor A, F is D xor B,
    P is A xor F, Q is B xor E, R is E xor ((B<<17) /\ M), rot(F,45,S).

unit(X) --> word(W), { X is (W>>11)/9007199254740992.0 }.

% Draw the shape-dependent weights before taking any choices, including
% Boolean-only cases. The float weights advance the child, never the parent.
spawn(R0, R, case(Weights,Fs,Child)) :-
    word(A,R0,R1), word(B,R1,R2), word(C,R2,R3), word(D,R3,R),
    gammas([0.08,0.8,0.12,2.2], [U,V,W,Z], rng(A,B,C,D), Mid),
    S is U+V+W+Z, P is U/S, Q is V/S, T is W/S, Weights = weights(P,Q,T),
    gammas([0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,
            0.125,0.125,0.125,0.125,0.125,0.25,0.25,4.0], Fs, Mid, Child).

gammas([],[]) --> [].
gammas([A|As],[V|Vs]) --> gamma_sample(A,V), gammas(As,Vs).

gamma_sample(A,V) -->
    ( {A < 1} ->
        {B is A+1}, gamma_sample(B,X), unit(U), {V is X * (U ** (1/A))}
    ; {D is A-1/3, C is 1/sqrt(9*D)}, gamma_loop(D,C,V)
    ).

gamma_loop(D,C,V) -->
    unit(A), unit(B),
    {X is sqrt(-2*log(1-A))*cos(2*pi*B), T is 1+C*X},
    ( {T =< 0} -> gamma_loop(D,C,V)
    ; unit(U), {H is T*T*T},
      ( {U < 1-0.0331*X*X*X*X ; U =:= 0 ; log(U) < 0.5*X*X + D*(1-H+log(H))} ->
          {V is D*H}
      ; gamma_loop(D,C,V)
      )
    ).

% Multiply-high selection with a second word only for the ambiguous residue.
index(N,I) -->
    word(W), {Product is N*(W>>32), Hi is Product>>32, Lo is Product /\ 0xffffffff},
    ( {Lo > 4294967296-N} ->
        word(V), {I is Hi+((Lo+((N*(V>>32))>>32))>>32)}
    ; {I = Hi}
    ).

pick(Pool,X) --> {length(Pool,N)}, index(N,I), {nth0(I,Pool,X)}.

choose(boolean(P),V,S0,S) :-
    number(P), P >= 0, P =< 1,
    ( P =:= 1 -> V=true, S=S0
    ; P =:= 0 -> V=false, S=S0
    ; S0=simple -> V=false, S=S0
    ; S0=case(A,Fs,R0), S=case(A,Fs,R), word(W,R0,R),
      ( W < truncate(P*18446744073709551616) -> V=true ; V=false )
    ).
choose(integer(L,H),V,S0,S) :-
    integer(L), integer(H), L =< H,
    ( L=H -> V=L, S=S0
    ; S0=simple -> V is max(L,min(0,H)), S=S0
    ; S0=case(A,Fs,R0), S=case(A,Fs,R), sample(A,L,H,V,R0,R)
    ).

special(X) :- between(-8,8,X).
special(X) :- between(4,13,I), member(D,[-1,0]), member(S,[-1,1]), X is S*((1<<I)+D).
special(X) :- member(I,[15,31,63]), (X is -(1<<I) ; X is (1<<I)-1).

base(X) :- between(16,65,I), X is 1<<I.
base(X) :- between(5,19,I), X is 10^I.
base(X) :- between(9,20,I), factorial(I,X).
base(X) :- member(X,[510510,6469693230,304250263527210,32589158477190044730]).
factorial(0,1) :- !.
factorial(N,V) :- M is N-1, factorial(M,W), V is W*N.
diffuse(X) :- base(Y), member(S,[-1,1]), between(-1,1,D), X is S*(Y+D).

% Build this ground fact once. SWI 9.2.9 can abort in trie_gen_compiled/2
% under repeated backtracking over a table containing these large integers.
:- dynamic landmarks/2.
:- retractall(landmarks(_,_)),
   setof(X,special(X),A), setof(X,diffuse(X),B), assertz(landmarks(A,B)).

pool(L,H,A,B) :-
    landmarks(As,Bs), include(between(L,H),As,A), include(between(L,H),Bs,B).

sample(weights(P,Q,T),L,H,V) -->
    unit(U), {pool(L,H,A,B)},
    ( {L < -(1<<127) ; H >= (1<<127)} -> huge(P,Q,T,U,A,L,H,V)
    ; {H-L < 256} ->
        {append([L,H|A],B,Xs), sort(Xs,Pool), length(Pool,N)},
        ( {U < min(0.5,0.01*N)} -> pick(Pool,V) ; continuous(L,H,V) )
    ; {U < P} -> {J is L+1, K is H-1}, pick([L,H,J,K],V)
    ; {U < P+Q, A \= []} -> pick(A,V)
    ; {U < P+Q+T, B \= []} -> pick(B,V)
    ; continuous(L,H,V)
    ).

outer(X,V) :- F is 1.0+abs(X), K is msb(truncate(F)),
    Z is (K+log(F/(1<<K))/log(2))/13, V is 0.5+sign(X)*0.5*(Z/sqrt(2+Z*Z)).
cdf(X,V) :-
    ( X < -256 -> outer(X,Y), V is 1.5128493557095921*Y
    ; X =< 256 -> V is 0.4544300216602538+0.09113995667949251*((X+256)/512)
    ; outer(X,Y), V is 0.4544300216602538+0.09113995667949251+1.5128493557095921*(Y-0.6996197804195076)
    ).

inverse(U,V) :-
    E=0.4544300216602538, B=0.09113995667949251, A=1.5128493557095921,
    ( E < U, U < E+B -> V is -256+512*((U-E)/B)
    ; ( U =< E -> P is U/A ; P is 0.6996197804195076+(U-E-B)/A ),
      Y is 13*((2*P-1)/sqrt(2*P*(1-P))), T is abs(Y)*log(2),
      expm1(T,Z), V is sign(Y)*Z
    ).

% SunPro reduction for the positive quantile tail. See LICENSE.expm1.
expm1(V,R) :-
    K is round(V*1.4426950408889634),
    Hi is V-K*0.6931471803691238, Lo is K*1.9082149292705877e-10,
    X is Hi-Lo, C is Hi-X-Lo, H is 0.5*X*X,
    Poly is 1.0+H*(-0.03333333333333313+H*(0.0015873015872548146+
        H*(-7.936507578674879e-5+H*(4.008217827329362e-6+H*(-2.0109921818362437e-7))))),
    T is 3.0-Poly*0.5*X, E is X*(H*((Poly-T)/(6.0-X*T))-C)-C-H,
    Scale is 2.0**K,
    ( K > 56 -> R is (X-E+1.0)*Scale-1.0
    ; K < 20 -> R is (X-E+(1.0-1.0/Scale))*Scale
    ; R is (X-(E+1.0/Scale)+1.0)*Scale
    ).

word128(X) --> word(A), word(B), {X is A \/ (B<<64)}.
continuous(L,H,V) -->
    {X is L-0.5, Y is H+0.5, cdf(X,A), cdf(Y,B)},
    ( {B-A < 1.0e-13} ->
        word128(W), {N is H-L+1, P is W*N, Lo is P mod (1<<128)},
        ( {Lo > (1<<128)-N} -> word128(U), {V is L+(P>>128)+((Lo+((U*N)>>128))>>128)}
        ; {V is L+(P>>128)}
        )
    ; unit(U), {F is A+U*(B-A), inverse(F,G), V is min(H,max(L,round(G)))}
    ).

huge(P,Q,T,U,A,L,H,V) -->
    ( {U < P} -> {J is L+1, K is H-1, list_to_set([L,H,J,K],Pool)}, pick(Pool,V)
    ; {U < P+Q, A \= []} -> pick(A,V)
    ; {U < P+Q+T, Max is min(128,msb(H-L)+1),
       setof(X,I^S^(between(1,Max,I),member(S,[-1,1]),X is S*(1<<I),between(L,H,X)),Powers)}
      -> pick(Powers,V)
    ; magnitude(L,H,V)
    ).

magnitude(L,H,V) -->
    unit(U),
    {C is max(L,min(0,H)), Minus is C-L, Plus is H-C, Span is max(Minus,Plus),
     % Clamp only the floating-point argument to the largest finite binary64.
     cdf(-0.5,A), Top is min(Span, (1<<1024)-(1<<971))+0.5, cdf(Top,B), R is A+U*(B-A), inverse(R,X),
     ( X < 0.5 -> Width=0 ; Width is min(msb(Span),msb(round(X)))+1 )},
    ( {Width =:= 0} -> {M=0}
    ; {Floor is 1<<(Width-1), Room is min(Floor-1,Span-Floor), (Room=:=0 -> Bits=0 ; Bits is msb(Room)+1)},
      below(Room,Bits,D), {M is Floor+D}
    ),
    ( {M > Minus} -> {V is C+M}
    ; {M > Plus} -> {V is C-M}
    ; word(W), {V is C+M*(1-2*(W>>63))}
    ).

below(Room,Bits,V) -->
    bytes(Bits,0,0,X), {Y is X mod (1<<Bits)},
    ( {Y =< Room} -> {V=Y} ; below(Room,Bits,V) ).

bytes(Bits,I,A,V) -->
    ( {I >= Bits} -> {V=A}
    ; word(W), {B is A \/ (((W>>32) /\ 255)<<I), J is I+8}, bytes(Bits,J,B,V)
    ).
