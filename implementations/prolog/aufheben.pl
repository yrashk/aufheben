:- module(aufheben, [check/5, run/6, draw/4, replay_float/3]).
:- use_module(sampler).
:- use_module(products).
:- use_module(addresses).
:- use_module(floats).
:- reexport(float_tape,[float_blob/2]).
:- reexport(integer_tape).
:- use_module(library(lists)).
:- meta_predicate check(+, +, +, 1, -).
:- meta_predicate run(+, +, +, 2, -, -).

% A property succeeds at least once or fails. Commit to the first proof
% before asking for another case. Errors in a property propagate to callers.
check(G,Seed,Budget,Property,Outcome) :-
    run(G,Seed,Budget,property(Property),_,Outcome).

property(P,X,V) :- ( call(P,X) -> V=pass ; V=fail ).

run(G,Seed,Budget,Judge,Trace,Result) :- product(G), !,
    integer(Budget), Budget > 0, seed(Seed,R0),
    product_run(G,R0,Budget,Judge,Trace,Result).
run(G,Seed,Budget,Judge,Trace,Result) :-
    integer(Budget), Budget > 0, seed(Seed,R0),
    ( Budget > 1 -> Start=simple ; Start=random ),
    loop(Start,G,Judge,R0,Budget,0,0,Trace,Result).

loop(Start,G,Judge,R0,Budget,Valid,Invalid,[trial(X,V,Nodes)|Rest],Result) :-
    ( Start=simple -> Child=simple, R=R0 ; spawn(R0,R,Child) ),
    once(draw(G,X,Nodes,Child)),
    once(call(Judge,X,V)),
    ( V=fail -> Rest=[], Result=counterexample(X)
    ; V=pass ->
        N is Valid+1,
        ( ( N >= Budget ; Nodes=[] ) -> Rest=[], Result=passed(N)
        ; loop(random,G,Judge,R,Budget,N,Invalid,Rest,Result) )
    ; V=reject(Suppress) ->
        M is Invalid+1,
        ( Valid < 10, M >= 50, Suppress=false -> Rest=[], Result=filtered
        ; M > 458+100*Valid -> Rest=[], (Valid=0 -> Result=unsatisfiable ; Result=passed(Valid))
        ; loop(random,G,Judge,R,Budget,Valid,M,Rest,Result) )
    ).

product(tuple(_)).
product(dependent(_,_)).

draw(G,X,Nodes,Child) :- product(G), !, product_draw(G,X,Nodes,Child).
draw(G,X,Nodes,Child) :- generate(G,X,Nodes,Child,_).

generate(constant(X),X,[],R,R).
generate(integer(L,H),X,[integer(L,H,X)],R0,R) :- choose(integer(L,H),X,R0,R).
generate(boolean(P),X,[boolean(P,X)],R0,R) :- choose(boolean(P),X,R0,R).
generate(affine(G,A,B),X,Nodes,R0,R) :- generate(G,Y,Nodes,R0,R), X is A*Y+B.
generate(sample(Values),X,Nodes,R0,R) :-
    length(Values,N), H is N-1, generate(integer(0,H),I,Nodes,R0,R), nth0(I,Values,X).
generate(pair(A,B),X-Y,Nodes,R0,R) :-
    generate(A,X,L,R0,R1), generate(B,Y,M,R1,R), append(L,M,Nodes).
generate(G,X,Nodes,R0,R) :- address(G,X,Nodes,R0,R).
generate(floating(W,P),X,Nodes,R0,R) :- float_draw(W,P,X,Nodes,R0,R).

replay_float(G,Blob,Value) :- replay_choice(G,Blob,Value,_).
