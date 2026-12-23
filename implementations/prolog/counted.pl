:- module(counted, [run_counted/6]).
:- use_module(products).
:- use_module(sampler).
:- use_module(integer_tape).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- meta_predicate run_counted(+, +, +, 2, -, -).

% The judge sees the count alone. A completed callback must reproduce
% its verdict during confirmation. Interrupted reads never call the judge.
run_counted(counted(H,Mode),Seed,Budget,Judge,History,Result) :-
    integer(Budget), Budget>0, seed(Seed,R0),
    product_run(counted(H,Mode),R0,Budget,by_count(Judge),Trials,Outcome,R),
    maplist(generated,Trials,Generation),
    ( Outcome=counterexample(Xs) ->
        H=<65, length(Xs,N), Initial=[N|Xs],
        confirmations(5,Judge,Initial,Confirm),
        reductions(Initial,Probes),
        neighbors(N,H,Mode,R,More),
        append(Probes,More,All), maplist(attempt(H,Mode,Judge),All,Shrinks),
        integer_list_blob([0],Blob), counted_choices(integer(0,H),Mode,Blob,[],Nodes),
        once(call(Judge,0,V)), V=fail,
        Final=step(final,none,[0],fail,Nodes),
        append([Generation,Confirm,Shrinks,[Final]],History), Result=counterexample([],Blob)
    ; History=Generation, Result=Outcome ).

by_count(Judge,Xs,V) :- length(Xs,N), call(Judge,N,V).

generated(trial(Xs,V,Nodes),step(generate,none,[N|Xs],V,Nodes)) :- length(Xs,N).

confirmations(0,_,_,[]) :- !.
confirmations(K,Judge,Values,[step(unreported,none,Values,fail,null)|Rest]) :-
    Values=[N|_], once(call(Judge,N,V)), V=fail,
    J is K-1, confirmations(J,Judge,Values,Rest).

% The first coarse probe can discover zero without marking it accepted.
% For a long sequence, probe individual small elements in source order,
% then simplify repeated values cumulatively until the count changes.
reductions([0],[]) :- !.
reductions([N|_],[probe([0],false)]) :- N=<10, !.
reductions(Initial,Probes) :-
    findall(probe(Next,false),
            (nth0(I,Initial,X,Rest), between(1,10,X), nth0(I,Next,0,Rest)),Singles),
    list_to_set(Initial,Distinct), Initial=[N|_],
    findall(X,(member(X,Distinct), X>0, selectchk(X,Initial,Tail), memberchk(X,Tail)),Repeated),
    grouped(Repeated,N,Initial,Groups),
    append(Singles,Groups,Probes).

grouped([],_,_,[probe([0],true)]).
grouped([N|_],N,_,[probe([0],true)]) :- !.
grouped([X|Xs],N,Prev,[probe(Next,true)|Rest]) :-
    maplist(zero(X),Prev,Next), grouped(Xs,N,Next,Rest).

zero(X,Y,Z) :- ( X=:=Y -> Z=0 ; Z=Y ).

% Only size probes may extend a prefix. Neighbor probes immediately
% exhaust the one-choice tape. An accepted reduction restarts the sweep.
neighbors(N,H,Mode,R,Probes) :-
    ( H=:=0 -> Sizes=[] ; list_to_set([1,H],Sizes) ),
    Last is min(5,H-1),
    findall(probe([K],false),(between(1,6,_),between(2,Last,K),K=\=N),Dry),
    sizes(Sizes,H,Mode,First,R,Mid),
    ( N>10 -> sizes(Sizes,H,Mode,Second,Mid,_), append([First,Dry,Second,Dry],Probes)
    ; append(First,Dry,Probes) ).

sizes([],_,_,[],R,R).
sizes([N|Ns],H,Mode,[probe([N|Xs],false)|Rest],R0,R) :-
    spawn(R0,Next,Child), limit(H,Mode,N,High),
    K is min(16,N), length(Xs,K),
    readings(High,Xs,Child,_), sizes(Ns,H,Mode,Rest,Next,R).

readings(_,[]) --> [].
readings(H,[X|Xs]) --> choose(integer(0,H),X), readings(H,Xs).

limit(H,shared,N,Limit) :- Limit is H // max(1,N).
limit(H,each,_,H).

attempt(H,Mode,Judge,probe([N|Xs],Accepted),
        step(shrink,Accepted,[N|Xs],V,[integer(0,H,N)|Nodes])) :-
    limit(H,Mode,N,High), maplist(reading(High),Xs,Nodes),
    ( length(Xs,N) -> once(call(Judge,N,V)) ; V=interrupted ),
    ( Accepted=true -> V=fail ; true ).

reading(H,X,integer(0,H,X)) :- between(0,H,X).
