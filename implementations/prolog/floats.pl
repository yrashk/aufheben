:- module(floats, [float_draw/6, replay_choice/4]).
:- use_module(ieee).
:- use_module(float_tape).
:- use_module(sampler).
:- use_module(library(lists)).
:- use_module(library(apply)).

% Restore the caller's arithmetic policy before invoking the property.
float_draw(W,P,X,Nodes,S0,S) :-
    with_ieee(trial(W,P,X,Nodes,S0,S)).

% Validate the saved binary64 value before rounding to the public width.
replay_choice(floating(W,P),Blob,X,floating(C,Raw)) :-
    read_float_bits(Blob,Bits),
    with_ieee((domain(W,P,D), real(64,Bits,Raw), valid(D,Raw),
               constraints(D,C), project(D,Raw,X))).

with_ieee(Goal) :-
    current_prolog_flag(float_overflow,Old),
    setup_call_cleanup(set_prolog_flag(float_overflow,infinity),
        once(Goal), set_prolog_flag(float_overflow,Old)).

trial(W,P,X,[floating(C,Raw)],S0,S) :-
    domain(W,P,D), constraints(D,C),
    ( S0=simple -> simplest(D,Raw), S=simple
    ; S0=case(A,Weights,R0), S=case(A,Weights,R),
      sum_list(Weights,Total), sampler:unit(U,R0,R1),
      select_category(Weights,Total,U,0.0,0,I), sample(D,I,Raw,R1,R) ),
    project(D,Raw,X).

option(P,K,Default,X) :- (get_dict(K,P,V) -> X=V ; X=Default).

domain(W,P,D) :-
    format_spec(W,E,M,N,T,Max),
    option(P,lo,-1.0Inf,L0), option(P,hi,1.0Inf,H0),
    A is float(L0), B is float(H0),
    ( get_dict(lo_open,P,true) -> successor(W,A,L) ; L=A ),
    ( get_dict(hi_open,P,true) -> Neg is -B, successor(W,Neg,Y), H is -Y ; H=B ),
    L =< H, \+ (L == 0.0,H == -0.0),
    ( L == -1.0Inf, H == 1.0Inf -> Unbounded=true ; Unbounded=false ),
    ( (L == -1.0Inf ; H == 1.0Inf) -> Infinite=true ; Infinite=false ),
    ( L<N,H> -N -> Min=T ; Min=N ),
    option(P,allow_nan,Unbounded,Nan), option(P,allow_infinity,Infinite,Inf),
    option(P,snm,Min,Small), Small>0,
    D=d{width:W,e:E,m:M,normal:N,tiny:T,largest:Max,l:L,h:H,nan:Nan,inf:Inf,min:Small}.

constraints(D,C) :-
    float_wire(D.l,L), float_wire(D.h,H),
    C=_{min_value:L,max_value:H,allow_nan:D.nan,allow_infinity:D.inf,smallest_nonzero_magnitude:D.min}.

valid(_,none) :- !, fail.
valid(D,nan(_)) :- !, D.nan=true.
valid(D,X) :-
    X >= D.l, X =< D.h,
    ( float_class(X,infinite) -> D.inf=true
    ; X == 0.0 -> D.h \== -0.0
    ; X == -0.0 -> D.l \== 0.0
    ; abs(X) >= D.min ).

simplest(D,X) :-
    ( D.l>0 -> L is max(D.l,D.min), simple_positive(L,D.h,X)
    ; D.h<0 -> L is max(-D.h,D.min), H is -D.l, simple_positive(L,H,Y), X is -Y
    ; D.h =:= 0 -> X=D.h ; X=0.0 ).

simple_positive(L,H,X) :-
    ( L == 1.0Inf -> X=L
    ; ceiling(L) =< H -> X is float(ceiling(L))
    ; pattern(64,L,A), pattern(64,H,B), clear_bits(A,B,V), real(64,V,X) ).
clear_bits(A,B,V) :-
    Next is B /\ (B-1),
    ( B /\ 0xfffffffffffff =\= 0, Next>=A -> clear_bits(A,Next,V) ; V=B ).

project(D,X,Y) :-
    ( (D.width=64 ; X=nan(_) ; float_class(X,infinite)) -> Y=X
    ; pattern(32,X,B), real(32,B,Z),
      ( float_class(Z,infinite) ->
          L is max(D.l,-D.largest), H is min(D.h,D.largest),
          pattern(64,X,Bits), F is (Bits /\ 0xfffffffffffff)/0xfffffffffffff,
          V is L+(H-L)*F, pattern(32,V,Q), real(32,Q,Y)
      ; Y=Z ) ).

select_category([],_,_,_,_,16).
select_category([W|Ws],T,U,Prev,I,C) :-
    Next is Prev+W/T,
    ( U<Next -> C=I ; J is I+1, select_category(Ws,T,U,Next,J,C) ).

flip(B) --> sampler:word(W), { B is W>>63 }.

% The 64-bit interval sampler consumes one word even on a singleton.
uniform(A,B,X) -->
    sampler:word(W),
    { N is B-A+1, P is W*N, Low is P /\ 0xffffffffffffffff },
    ( {Low > (1<<64)-N} ->
        sampler:word(V), { Carry is (Low+((V*N)>>64))>>64 }
    ; {Carry=0} ),
    { X is A+(P>>64)+Carry }.

sample(D,I,X) -->
    category(I,D,Candidate),
    ( {valid(D,Candidate)} -> {X=Candidate}
    ; flip(Coin),
      ( {Coin=1} -> signed_sample(D,16,V) ; {V=none} ),
      ( {V\==none} -> {X=V}
      ; sampler:unit(T),
        { format_spec(64,_,_,_,_,Max),
          Z is max(D.l,-Max)*(1.0-T)+min(D.h,Max)*T,
          (valid(D,Z) -> X=Z ; simplest(D,X)) } ) ).

pick(D,Values,X) -->
    { include(valid(D),Values,Allowed), list_to_set(Allowed,Pool) },
    ( {Pool=[]} -> {X=none} ; sampler:pick(Pool,X) ).

% Boundary candidates treat binary64 negative zero as adjacent to positive
% zero. Excluding an endpoint instead skips both signs of zero.
neighbor(64,-0.0,0.0) :- !.
neighbor(W,X,Y) :- successor(W,X,Y).

category(0,D,X) --> !,
    { neighbor(D.width,D.l,A), B is D.l+1.0, C is D.h-1.0,
      Neg is -D.h, neighbor(D.width,Neg,V), Y is -V },
    pick(D,[D.l,D.h,A,B,C,Y],X).
category(9,D,X) --> !,
    ( {D.nan=true} ->
        flip(Sign), flip(Quiet),
        ( {Quiet=1} -> {Payload is 1<<51} ; uniform(1,0xfffffffffffff,Payload) ),
        { Bits is (Sign<<63) + 0x7ff0000000000000 + Payload, X=nan(Bits) }
    ; {X=none} ).
category(10,D,X) --> !, pick(D,[1.0Inf,-1.0Inf],X).
category(11,D,X) --> !, {Y is -D.largest}, pick(D,[D.largest,Y],X).
category(12,D,X) --> !, {A is 2.0**(D.m+1), B is -A}, pick(D,[A,B],X).
category(13,D,X) --> !, pick(D,[0.0,-0.0],X).
category(15,D,X) --> !, fraction(D,X).
category(16,_,none) --> !.
category(I,D,X) --> signed_sample(D,I,X).

signed_sample(D,I,X) -->
    flip(S), try_sign(D,I,S,A),
    ( {A=none} -> {Other is 1-S}, try_sign(D,I,Other,X) ; {X=A} ).

try_sign(D,I,S,X) -->
    { format_spec(64,_,_,_,_,Max),
      ( S=1 -> A is max(D.min,-D.h), B is min(Max,-D.l)
      ; A is max(D.min,D.l), B is min(Max,D.h) ) },
    ( {A>B} -> {X=none}
    ; magnitude(I,D,A,B,V), { (V\==none,S=1 -> X is -V ; X=V) } ).

% Exponent bands always use binary64, even before a binary32 projection.
band(A,B,X) -->
    ( {A>B} -> { X=none }
    ; { pattern(64,A,L), pattern(64,B,H), Low is L>>52, High is H>>52 },
      uniform(Low,High,E),
      { Base is E<<52, F is max(Base,L), G is min(Base+0xfffffffffffff,H) },
      uniform(F,G,Bits), {real(64,Bits,X)} ).

magnitude(1,D,A,B,X) --> !,
    { L is max(A,D.normal), H is min(B,0.09999999999999999) }, band(L,H,X).
magnitude(2,D,A,B,X) --> !,
    { L is max(A,D.tiny), H is min(B,D.normal-D.tiny) }, band(L,H,X).
magnitude(3,D,A,B,X) --> !,
    { patterns(D,A,B,L,H), pattern(D.width,1.0,One) },
    sampler:index(D.m,I), flip(Side),
    { Span is 1<<(D.m-1-I), Other is 1-Side },
    ( { ( near_one(Side,One,Span,L,H,F,G) ; near_one(Other,One,Span,L,H,F,G) ) } ->
        uniform(F,G,Bits), {real(D.width,Bits,X)}
    ; {X=none} ).
magnitude(I,D,A,B,X) --> {memberchk(I,[4,5])}, !,
    { ( I=5 -> Shift=0.5, Start=0, End is (1<<D.m)-1
      ; Shift=0.0, Start=1, End is 1<<(D.m+1) ),
      L is max(Start,ceiling(A-Shift)), H is min(End,floor(B-Shift)) },
    ( { L>H } -> { X=none }
    ; { bit_length(L,J),bit_length(H,K),N is K-J+1 }, sampler:index(N,T),
      { Limit is 1<<(J+T), F is max(L,Limit>>1), G is min(H,Limit-1) },
      uniform(F,G,V), { X is V+Shift } ).
magnitude(6,D,A,B,X) --> !,
    { L is max(A,2.0**D.e), H is min(B,D.largest) }, band(L,H,X).
magnitude(I,D,A,B,X) --> {memberchk(I,[7,8])}, !,
    { ( I=7 -> K is (1+D.e)//2, J is K-1 ; K is (1-D.e)//2, J is K-2 ),
      L is max(A,2.0**J), H is min(B,nexttoward(2.0**(K+1),0.0)) }, band(L,H,X).
magnitude(14,D,A,B,X) --> !,
    { patterns(D,A,B,L,H), F is max(1,(L+(1<<D.m)-1)>>D.m), G is H>>D.m },
    ( {F>G} -> {X=none}
    ; uniform(F,G,Exp), flip(Coin),
      { Base is Exp<<D.m, ( Coin=1,Base>L -> V is Base-1 ; V=Base ), real(D.width,V,X) } ).
magnitude(16,_,A,B,X) --> band(A,B,X).

bit_length(0,0) :- !.
bit_length(X,K) :- K is msb(X)+1.
patterns(D,A,B,L,H) :-
    Top is min(D.largest,B), pattern(D.width,A,L), pattern(D.width,Top,H).
near_one(S,One,Span,L,H,F,G) :-
    ( S=1 -> F is max(L,One-2*Span+1), G is min(H,One-1)
    ; F is max(L,One), G is min(H,One+Span-1) ), F=<G.

fraction(D,X) -->
    flip(Decimal),
    ( {Decimal=1} -> sampler:index(8,K), { Q is 10^(K+1), Last is 100*Q, Div=5 }
    ; uniform(1,500,J), { Q is 2*J+1, Last=300, Div=Q } ),
    uniform(1,Last,N), flip(Sign),
    { ( N mod Div =:= 0 -> Num is N+1 ; Num=N ),
      A is ((1-2*Sign)*Num)/Q, B is -A },
    ( {valid(D,A)} -> {X=A}
    ; {valid(D,B)} -> {X=B}
    ; {Span is D.h-D.l, float_class(Span,infinite)} -> {X=none}
    ; uniform(1,500,R), { Den is 2*R+1, Top is Den-1 },
      uniform(1,Top,V), { X is D.l+(D.h-D.l)*(V/Den) } ).
