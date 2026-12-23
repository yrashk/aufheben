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
        ( Verdict=fail ->
            Best=[0], neighbors(N,H,Plan), execute(Plan,H,Mode,Judge,R,Rest)
        ; Verdict=pass, H=<10, positive(Initial,H,Mode,Judge,R,Rest,Best) )
    ; Best=[0],
      ( N=0 -> Coarse=[] ; reductions(Initial,Coarse) ),
      neighbors(N,H,More), append(Coarse,More,Plan),
      execute(Plan,H,Mode,Judge,R,Steps) ).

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

% Keep the first reading and ask the judge whether one is enough.
% A filtered count is evaluated before the failure interval.
positive([N,A|Xs],H,Mode,Judge,R,Steps,Best) :-
    ( N=1 -> Verdict=fail, Steps=Rest
    ; attempt(H,Mode,Judge,probe([1,A],Accepted),One),
      One=step(_,_,_,Verdict,_), Steps=[One|Rest],
      ( Verdict=fail -> Accepted=true ; Accepted=false ) ),
    ( Verdict=fail ->
        Best=[1,0],
        ( A>0 -> Coarse=[probe([1,0],false)] ; Coarse=[] ),
        sweep(N,[A],H,Mode,[[1,A]],Later),
        append(Coarse,Later,Plan), execute(Plan,H,Mode,Judge,R,Rest)
    ; Xs=[B|_], Best=[2,0,0],
      Fresh=extend([1],16),
      execute([Fresh,Fresh,Fresh],H,Mode,Judge,R,Short,Next),
      findall(X,member(step(_,_,[1,X],_,_),Short),Drawn),
      pair_plan(N,A,B,H,Mode,[A|Drawn],Plan),
      execute(Plan,H,Mode,Judge,Next,Long), append(Short,Long,Rest) ).

% Deletion probes may revisit an earlier one-reading attempt. Preserve
% their order, but check each distinct completed tape only once.
pair_plan(N,A,B,H,Mode,Seen,Plan) :-
    limit(H,Mode,2,Bound),
    ( N>2 -> Pair=[probe([2,A,B],true)] ; Pair=[] ),
    ( A>0 -> Left=[probe([2,0,B],false)] ; Left=[] ),
    ( B>0 -> Right=[probe([2,A,0],false)] ; Right=[] ),
    ( A=:=2, \+ memberchk(1,Seen) ->
        Early=[probe([1,1],false)], Known=[1|Seen]
    ; Early=[], Known=Seen ),
    ( A>0, B>0 -> Zero=[probe([2,0,0],true)] ; Zero=[] ),
    list_to_set([0,1,2,4,3,7,8,Bound],Offsets),
    findall(probe([1,X],false),
            (member(X,Offsets), X=<Bound, \+ memberchk(X,Known)),Shorter),
    sweep(N,[A,B],H,Mode,[[2,A,0],[2,0,B]],Later),
    append([Pair,Left,Right,Early,Zero,Shorter,Later],Plan).

% A change to any surviving value restarts the size and neighbor sweep.
% Individual readings already seen on the first sweep are not retried.
sweep(N,Values,H,Mode,Known,Plan) :-
    length(Values,Size), length(Zeros,Size), maplist(=(0),Zeros),
    limit(H,Mode,Size,Bound), Start is Size+1,
    list_to_set([Start,H],Sizes),
    findall(extend([K|Zeros],16),(member(K,Sizes),between(Start,H,K)),Growth),
    list_to_set([1,Bound],Edges),
    elements(Zeros,Edges,Known,Outer),
    findall(extend(Xs,16),member(Xs,Outer),Bounds),
    Last is min(5,Bound), numlist(1,Last,Small),
    append(Outer,Known,Visited), elements(Zeros,Small,Visited,Inner),
    findall(probe(Xs,false),member(Xs,Inner),Interior),
    End is min(Size+5,H),
    findall(Proposal,(between(Start,End,K),
                     adjacent(K,N,H,Mode,Values,Zeros,Proposal)),Near),
    findall(P,(between(1,5,_),member(P,Near)),Retries),
    ( Values==Zeros -> Restart=[] ; append([Growth,Near,Retries],Restart) ),
    append([Growth,Bounds,Near,Interior,Retries,Restart],Plan).

elements(Zeros,Choices,Known,Probes) :-
    length(Zeros,Size),
    findall([Size|Xs],(nth0(I,Zeros,0,Rest),member(X,Choices),nth0(I,Xs,X,Rest),
                       \+ memberchk([Size|Xs],Known)),Probes).

adjacent(K,N,H,_,Values,Zeros,probe([K|Zeros],false)) :-
    length(Zeros,Size), K=\=Size+1, K=\=H, (K=:=N -> Values\==Zeros ; true).
adjacent(K,_,H,shared,_,Zeros,extend([K],Size)) :-
    length(Zeros,Size), H//K=\=H//Size, between(1,5,_).

% Even a complete prefix with an extension allowance consumes a child
% stream. This matters when the next proposal needs fresh readings.
execute(Plan,H,Mode,Judge,R,Steps) :- execute(Plan,H,Mode,Judge,R,Steps,_).

execute([],_,_,_,R,[],R).
execute([Command|Rest],H,Mode,Judge,R0,[Step|Steps],Final) :-
    ( Command=extend([N|Prefix],Allowance) ->
        spawn(R0,R,Child), limit(H,Mode,N,High),
        length(Prefix,Used), K is min(Allowance,N-Used), length(Tail,K),
        readings(High,Tail,Child,_), append(Prefix,Tail,Xs),
        Probe=probe([N|Xs],false)
    ; Probe=Command, R=R0 ),
    attempt(H,Mode,Judge,Probe,Step),
    execute(Rest,H,Mode,Judge,R,Steps,Final).

readings(_,[]) --> [].
readings(H,[X|Xs]) --> choose(integer(0,H),X), readings(H,Xs).

limit(H,shared,N,Limit) :- Limit is H // max(1,N).
limit(H,each,_,H).

attempt(H,Mode,Judge,probe([N|Xs],Accepted),
        step(shrink,Accepted,[N|Xs],V,[integer(0,H,N)|Nodes])) :-
    limit(H,Mode,N,High), maplist(reading(High),Xs,Nodes),
    ( length(Xs,N) -> once(call(Judge,N,V)) ; V=interrupted ),
    ( Accepted==true -> V=fail ; true ).

reading(H,X,integer(0,H,X)) :- between(0,H,X).
