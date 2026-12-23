:- module(ieee, [format_spec/6, pattern/3, real/3, successor/3, float_wire/2, draw_hex/2]).

% Values are SWI floats except NaNs, whose sign and payload SWI canonicalizes.
format_spec(32,127,23,1.1754943508222875e-38,1.401298464324817e-45,3.4028234663852886e38).
format_spec(64,1023,52,2.2250738585072014e-308,5.0e-324,1.7976931348623157e308).

pattern(64,nan(B),B) :- !.
pattern(W,X,B) :-
    format_spec(W,Bias,M,_,_,_),
    ( copysign(1.0,X) < 0 -> Sign is 1<<(W-1) ; Sign=0 ),
    ( X =:= 0 -> Magnitude=0
    ; float_class(X,infinite) -> Magnitude is (2*Bias+1)<<M
    ; float_parts(X,F,2,E),
      Sig is truncate(abs(F)*9007199254740992.0),
      Shift is 52-M+max(0,2-Bias-E),
      even_shift(Sig,Shift,Rounded),
      Magnitude is min((2*Bias+1)<<M,(max(0,E+Bias-2)<<M)+Rounded)
    ),
    B is Sign+Magnitude.

% Drop low bits with IEEE round-to-nearest, ties to even.
even_shift(X,0,X) :- !.
even_shift(X,K,Y) :-
    Q is X>>K, R is X-(Q<<K), Half is 1<<(K-1),
    ( (R>Half ; R=Half, Q /\ 1 =:= 1) -> Y is Q+1 ; Y=Q ).

real(W,B,X) :-
    format_spec(W,Bias,M,_,Tiny,_),
    Exp is (B>>M) /\ (2*Bias+1), Frac is B /\ ((1<<M)-1),
    ( Exp =:= 2*Bias+1, Frac>0 -> W=64, X=nan(B)
    ; ( Exp =:= 2*Bias+1 -> A=1.0Inf
      ; Exp=0 -> A is Frac*Tiny
      ; A is (1.0+Frac/(1<<M))*2.0**(Exp-Bias) ),
      ( B>>(W-1) =:= 1 -> X is -A ; X=A )
    ).

successor(W,X,Y) :-
    ( X =:= 0 -> format_spec(W,_,_,_,Y,_)
    ; X == 1.0Inf -> Y=X
    ; pattern(W,X,B), N is B+truncate(sign(X)), real(W,N,Y) ).

float_wire(X,Y) :-
    ( (X=nan(_) ; X == -0.0 ; float_class(X,infinite)) ->
        pattern(64,X,B), Y=["float",B]
    ; Y=X ).
draw_hex(X,["f64",Hex]) :- pattern(64,X,B), format(string(Hex),'~|~`0t~16r~16+',[B]).
