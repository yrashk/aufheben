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
        shrink(Initial,H,Mode,Judge,R,Shrinks,[Count|Best]),
        integer_list_blob([Count|Best],Blob),
        counted_choices(integer(0,H),Mode,Blob,Best,Nodes),
        once(call(Judge,Count,V)), V=fail,
        Final=step(final,none,[Count|Best],fail,Nodes),
        append([Generation,Confirm,Shrinks,[Final]],History), Result=counterexample(Best,Blob)
    ; History=Generation, Result=Outcome ).

by_count(Judge,Xs,V) :- length(Xs,N), call(Judge,N,V).

generated(trial(Xs,V,Nodes),step(generate,none,[N|Xs],V,Nodes)) :- length(Xs,N).

confirmations(0,_,_,[]) :- !.
confirmations(K,Judge,Values,[step(unreported,none,Values,fail,null)|Rest]) :-
    Values=[N|_], once(call(Judge,N,V)), V=fail,
    J is K-1, confirmations(J,Judge,Values,Rest).

% The small-count probe decides whether an empty batch is a solution.
% Reuse its verdict without calling the judge outside the reported history.
shrink(Initial,H,Mode,Judge,R,Steps,Best) :-
    Initial=[N|_],
    ( between(1,10,N) ->
        attempt(H,Mode,Judge,probe([0],false),Zero),
        Zero=step(_,_,_,Verdict,_), Steps=[Zero|Rest],
        ( Verdict=fail -> Best=[0], neighbors(N,H,Plan)
        ; Verdict=pass, H=<10, Best=[1,0], one_element(Initial,H,Mode,Plan) )
    ; Best=[0], Rest=Steps,
      ( N=0 -> Coarse=[] ; reductions(Initial,Coarse) ),
      neighbors(N,H,More), append(Coarse,More,Plan) ),
    execute(Plan,H,Mode,Judge,R,Rest).

% For a long sequence probe individual small elements in source order,
% then simplify repeated values cumulatively until the count changes.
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
neighbors(N,H,Probes) :-
    ( H=:=0 -> Sizes=[] ; list_to_set([1,H],Sizes) ),
    findall(extend([K],16),member(K,Sizes),Growth),
    Last is min(5,H-1),
    findall(probe([K],false),(between(1,6,_),between(2,Last,K),K=\=N),Dry),
    append(Growth,Dry,Sweep),
    ( N>10 -> append(Sweep,Sweep,Probes) ; Probes=Sweep ).

% A one-reading minimum keeps the first value while dropping the tail.
% A changed first reading restarts the sweep. The second sweep revisits
% sizes and incomplete neighbors, but skips already known element values.
one_element([N,First|_],H,Mode,Plan) :-
    ( N>1 -> Short=[probe([1,First],true)] ; Short=[] ),
    ( First>0 -> Zero=[probe([1,0],false)] ; Zero=[] ),
    list_to_set([2,H],Sizes),
    findall(extend([K,0],16),(member(K,Sizes),between(2,H,K)),Growth),
    list_to_set([1,H],Edges),
    findall(extend([1,X],16),(member(X,Edges), X=\=First),Bounds),
    Last is min(5,H),
    findall(probe([1,X],false),
            (between(2,Last,X), X=\=First, X=\=H),Interior),
    End is min(6,H),
    findall(Proposal,(between(2,End,K),adjacent(K,N,H,Mode,First,Proposal)),Near),
    findall(P,(between(1,5,_),member(P,Near)),Retries),
    ( First>0 -> append([Growth,Near,Retries],Restart) ; Restart=[] ),
    append([Short,Zero,Growth,Bounds,Near,Interior,Retries,Restart],Plan).

adjacent(K,N,H,_,First,probe([K,0],false)) :-
    K=\=2, K=\=H, (K=:=N -> First>0 ; true).
adjacent(K,_,_,shared,_,extend([K],1)) :- between(1,5,_).

% Even a complete prefix with an extension allowance consumes a child
% stream. This matters when the next proposal needs fresh readings.
execute([],_,_,_,_,[]).
execute([Command|Rest],H,Mode,Judge,R0,[Step|Steps]) :-
    ( Command=extend([N|Prefix],Allowance) ->
        spawn(R0,R,Child), limit(H,Mode,N,High),
        length(Prefix,Used), K is min(Allowance,N-Used), length(Tail,K),
        readings(High,Tail,Child,_), append(Prefix,Tail,Xs),
        Probe=probe([N|Xs],false)
    ; Probe=Command, R=R0 ),
    attempt(H,Mode,Judge,Probe,Step),
    execute(Rest,H,Mode,Judge,R,Steps).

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
