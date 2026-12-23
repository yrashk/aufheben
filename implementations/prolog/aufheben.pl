:- module(aufheben, [check/5, check/6, replay/5, run/6, draw/4, replay_float/3]).
:- use_module(sampler).
:- use_module(products).
:- use_module(addresses).
:- use_module(floats).
:- reexport(float_tape,[float_blob/2]).
:- reexport(integer_tape).
:- reexport(counted).
:- use_module(library(lists)).
:- use_module(library(apply), [maplist/3]).
:- meta_predicate check(+, +, +, 1, -).
:- meta_predicate check(+, +, +, 1, -, -).
:- meta_predicate replay(+, 1, +, -, -).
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
        ( rejection_limit(Valid,M,Suppress,Outcome) -> Rest=[], Result=Outcome
        ; loop(random,G,Judge,R,Budget,Valid,M,Rest,Result) )
    ).

product(counted(_,_)).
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

% check/5 keeps the first failing term. check/6 also reduces integer
% choices, records every property call and returns the final V1 tape.
check(G,Seed,Budget,Property,History,Result) :-
    callback_arity(G,_),
    run(G,Seed,Budget,property(Property),Trials,Outcome),
    maplist(generated_step,Trials,Generation),
    ( Outcome=counterexample(Initial) ->
        last(Trials,trial(Initial,fail,Nodes)),
        maplist(choice_value,Nodes,Start),
        confirm(5,Property,Initial,Confirmations),
        reduce_choices(G,Property,Start,Probes,Best),
        integer_list_blob(Best,Blob),
        recorded_case(G,Blob,Value,FinalNodes),
        require_failure(Property,Value,final),
        Final=step(final,none,Value,fail,FinalNodes),
        append([Generation,Confirmations,Probes,[Final]],History),
        Result=counterexample(Value,Blob)
    ; History=Generation, Result=Outcome ).

generated_step(trial(X,V,Nodes),step(generate,none,X,V,Nodes)).
choice_value(integer(_,_,X),X).

confirm(0,_,_,[]) :- !.
confirm(K,Property,X,[step(unreported,none,X,fail,null)|Tail]) :-
    require_failure(Property,X,confirm),
    J is K-1, confirm(J,Property,X,Tail).

require_failure(Property,X,Phase) :-
    ( call(Property,X) -> throw(error(unstable_property(Phase,X),check/6)) ; true ).

% Validate the whole recording before the property can observe a value.
replay(G,Property,Blob,Value,Verdict) :-
    recorded_case(G,Blob,Value,_),
    property(Property,Value,Verdict).

callback_arity(integer(_,_),1).
callback_arity(dependent(_,_),3).

recorded_case(G,Blob,Value,Nodes) :-
    callback_arity(G,N), exact_integer_choices(N,Blob,Choices),
    callback_case(G,Choices,Value,Nodes).

callback_case(integer(L,H),[X],X,[integer(L,H,X)]) :-
    between(L,H,X).
callback_case(dependent(L,H),[A,B,X],triple(A,B,X),
              [integer(L,H,A),integer(L,H,B),integer(Lo,Hi,X)]) :-
    between(L,H,A), between(L,H,B),
    Lo is min(A,B), Hi is max(A,B), between(Lo,Hi,X).

% Probe one coordinate at a time. On adoption, restart with the bounds
% of the new case. Each proposal strictly reduces the first changed
% coordinate under the ordering 0,1,-1,2,-2,... within its legal range.
reduce_choices(G,Property,Choices,Steps,Best) :-
    callback_case(G,Choices,_,Nodes),
    findall(Next,smaller_case(G,Nodes,Choices,Next),Candidates),
    try_choices(Candidates,G,Property,Choices,Steps,Best).

try_choices([],_,_,Best,[],Best).
try_choices([Next|Rest],G,Property,Choices,
            [step(shrink,Accepted,X,V,Nodes)|Steps],Best) :-
    callback_case(G,Next,X,Nodes), property(Property,X,V),
    ( V=fail ->
        Accepted=true, reduce_choices(G,Property,Next,Steps,Best)
    ; Accepted=false, try_choices(Rest,G,Property,Choices,Steps,Best) ).

smaller_case(G,Nodes,Choices,Next) :-
    nth0(I,Nodes,integer(L,H,X)),
    smaller_integer(L,H,X,Y),
    nth0(I,Choices,X,Tail), nth0(I,Changed,Y,Tail),
    repair_stop(G,Changed,Next).

% Moving an endpoint may strand the stop. Use the simplest legal stop
% for that proposal. A replay never repairs an incompatible recording.
repair_stop(integer(_,_),Choices,Choices).
repair_stop(dependent(_,_),[A,B,X],[A,B,Y]) :-
    Lo is min(A,B), Hi is max(A,B),
    ( between(Lo,Hi,X) -> Y=X ; Y is max(Lo,min(0,Hi)) ).

smaller_integer(L,H,X,Y) :-
    Target is max(L,min(0,H)), Distance is abs(X-Target), Distance>0,
    ( Y=Target
    ; X<0, Y is -X, Y=<H
    ; smaller_step(Distance,Step),
      Z is X-sign(X)*Step,
      ( Z<0, Y is -Z, Y=<H ; Y=Z ) ).

smaller_step(Distance,Step) :-
    Distance>1, Half is Distance//2,
    ( Step=Half ; smaller_step(Half,Step) ).
