:- module(counted, [run_counted/6, run_counted_sum/6, run_counted_sum/7]).
:- use_module(products).
:- use_module(sampler).
:- use_module(integer_tape).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- meta_predicate run_counted(+, +, +, 2, -, -).
:- meta_predicate run_counted_sum(+, +, +, 2, -, -).

:- meta_predicate run_counted_sum(+, +, +, +, 2, -, -).

% Keep the first failing packet unless the caller requests an empty minimum.
run_counted_sum(G,Seed,Budget,Judge,History,Result) :-
    run_counted_sum(G,Seed,Budget,false,Judge,History,Result).

run_counted_sum(counted(H,Mode),Seed,Budget,Shrink,Judge,History,Result) :-
    ( Shrink==false -> between(1,10,H), between(1,24,Budget)
    ; Shrink==true, between(0,65,H), between(1,33,Budget), ( Budget>1 -> true ; H=<10 ) ),
    run_packet(counted(H,Mode),Seed,Budget,Shrink,by_sum(Judge),History,Result).

by_sum(Judge,Xs,V) :- sum_list(Xs,Total), call(Judge,Total,V).

run_counted(G,Seed,Budget,Judge,History,Result) :-
    run_packet(G,Seed,Budget,true,by_count(Judge),History,Result).

% Judge sees complete packets only. Recheck every confirmation, then
% reconstruct the final callback from its serialized tape.
run_packet(counted(H,Mode),Seed,Budget,Shrink,Judge,History,Result) :-
    integer(Budget), Budget>0, seed(Seed,R0),
    product_run(counted(H,Mode),R0,Budget,Judge,Trials,Outcome,R),
    maplist(generated,Trials,Generation),
    ( Outcome=counterexample(Xs) ->
        length(Xs,N), Initial=[N|Xs],
        ( Shrink==true ->
            H=<65, confirmations(5,Judge,Initial,Confirm),
            shrink(Initial,H,Mode,Judge,R,Shrinks,[Count|Best])
        ; confirmations(4,Judge,Initial,Confirm),
          Shrinks=[], Count=N, Best=Xs ),
        integer_list_blob([Count|Best],Blob),
        counted_choices(integer(0,H),Mode,Blob,Best,Nodes),
        once(call(Judge,Best,V)), V=fail,
        Final=step(final,none,[Count|Best],fail,Nodes),
        append([Generation,Confirm,Shrinks,[Final]],History), Result=counterexample(Best,Blob)
    ; History=Generation, Result=Outcome ).

by_count(Judge,Xs,V) :- length(Xs,N), call(Judge,N,V).

generated(trial(Xs,V,Nodes),step(generate,none,[N|Xs],V,Nodes)) :- length(Xs,N).

confirmations(0,_,_,[]) :- !.
confirmations(K,Judge,Values,[step(unreported,none,Values,fail,null)|Rest]) :-
    Values=[_|Xs], once(call(Judge,Xs,V)), V=fail,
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
        ; Verdict=pass, H=<10,
          ( Judge=by_count(_) -> positive(Initial,H,Mode,Judge,R,Rest,Best)
          ; Initial=[N,X|_], X>0, Best=[1,1],
            ( N>1 -> Prefix=[probe([1,X],true)] ; Prefix=[] ),
            lower_price(N,X,Lower),
            sweep_from(N,[X],H,Mode,[[1,X],Best],1,Later),
            append([Prefix,[probe([1,0],false)],Lower,Later],Plan),
            execute(Plan,H,Mode,Judge,R,Rest),
            memberchk(step(shrink,false,[1,0],pass,_),Rest) ) )
    ; Best=[0],
      ( N=0 -> Coarse=[] ; reductions(Initial,Coarse) ),
      neighbors(N,H,More), append(Coarse,More,Plan),
      execute(Plan,H,Mode,Judge,R,Steps) ).

% Deleting the count leaves a one-word tape. If that word is the
% original count, the cached packet predicts both interrupted attempts.
lower_price(_,1,[]) :- !.
lower_price(N,N,[probe([1,1],true)]) :- !.
lower_price(_,X,[probe([X],false),probe([X],false),probe([1,1],true)]).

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

% Try shorter prefixes in ascending count order. A rejected or passing
% prefix is followed by three random continuations at that same count.
% The first failing prefix fixes the minimum for a count-only judge.
positive([N|Xs],H,Mode,Judge,R,Steps,[Size|Zeros]) :-
    shorten(1,N,Xs,H,Mode,Judge,R,Short,Size,Next),
    zeros(Size,Zeros), length(Kept,Size), append(Kept,_,Xs),
    findall(Tape,member(step(_,_,Tape,_,_),Short),Prior),
    ( Kept=[A] ->
        ( A>0 -> Coarse=[probe([1,0],false)] ; Coarse=[] ),
        sweep(N,[A],H,Mode,[[1,A]],Later),
        append(Coarse,Later,Plan)
    ; Kept=[A,B] ->
        findall(X,member([1,X],Prior),Seen),
        pair_plan(N,A,B,H,Mode,Seen,Plan)
    ; many_plan(N,Kept,H,Mode,[[N|Xs]|Prior],Plan) ),
    execute(Plan,H,Mode,Judge,Next,Long), append(Short,Long,Steps).

shorten(N,N,_,_,_,_,R,[],N,R) :- !.
shorten(K,N,Xs,H,Mode,Judge,R,[Step|Rest],Size,Final) :-
    length(Prefix,K), append(Prefix,_,Xs),
    attempt(H,Mode,Judge,probe([K|Prefix],Accepted),Step),
    Step=step(_,_,_,Verdict,_),
    ( Verdict=fail -> Accepted=true, Rest=[], Size=K, Final=R
    ; Accepted=false, Fresh=extend([K],16),
      execute([Fresh,Fresh,Fresh],H,Mode,Judge,R,Trials,Next),
      J is K+1, shorten(J,N,Xs,H,Mode,Judge,Next,Tail,Size,Final),
      append(Trials,Tail,Rest) ).

zeros(N,Xs) :- length(Xs,N), maplist(=(0),Xs).

% Deletion probes may revisit an earlier one-reading attempt. Preserve
% their order, but check each distinct completed tape only once.
pair_plan(N,A,B,H,Mode,Seen,Plan) :-
    limit(H,Mode,2,Bound),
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
    append([Left,Right,Early,Zero,Shorter,Later],Plan).

% Preserve first visits, including probes that failed to consume their
% tape. Only complete attempts predict an overrun for a shorter prefix.
unique([],Seen,[],Seen).
unique([probe(Xs,Accepted)|Ps],Seen,Plan,Final) :-
    ( memberchk(Xs,Seen) -> Next=Seen, Plan=Rest
    ; Next=[Xs|Seen], Plan=[probe(Xs,Accepted)|Rest] ),
    unique(Ps,Next,Rest,Final).

many_plan(N,Kept,H,Mode,Prior,Plan) :-
    length(Kept,S), limit(H,Mode,S,Bound),
    findall(probe([S|Xs],false),
            (nth0(I,Kept,_,Rest), nth0(I,Xs,0,Rest)),Singles),
    equal_groups(S,Kept,Groups,Remaining),
    zero_prefixes(S,Remaining,Prefixes),
    append([Singles,Groups,Prefixes],Coarse),
    unique(Coarse,Prior,Head,Known),
    Short is S-1, First is max(1,S-8),
    findall(probe([Short|Xs],false),
            (between(First,Short,I),zeros(I,Xs),
             \+ (member(T,Known),append([Short|Xs],_,T))),Partial),
    smaller_counts(S,Bound,Smaller),
    append(Partial,Smaller,All), unique(All,Known,Middle,Seen),
    sweep(N,Kept,H,Mode,Seen,Later),
    append([Head,Middle,Later],Plan).

% A repeated count is itself eligible for replacement. Retry these
% substitutions after simplifying the remaining equal-value groups.
equal_groups(S,Values,Probes,Best) :-
    ( memberchk(S,Values) ->
        Half is S//2, A is S-2, B is S-1,
        findall(probe([K|Xs],false),
                (member(K,[Half,A,B]),length(Prefix,K),append(Prefix,_,Values),
                 maplist(substitute(S,K),Prefix,Xs)),Changes)
    ; Changes=[] ),
    list_to_set([S|Values],Distinct),
    findall(X,(member(X,Distinct), X>0, selectchk(X,Values,Tail),memberchk(X,Tail)),Repeated),
    clear_groups(Repeated,S,Values,Series,Best),
    ( Best==Values -> Again=[] ; equal_groups(S,Best,Again,_) ),
    append([Changes,Series,Again],Probes).

substitute(X,Y,A,B) :- ( X=:=A -> B=Y ; B=A ).

clear_groups([],_,Xs,[],Xs).
clear_groups([X|Xs],S,Values,[probe([S|Next],true)|Rest],Best) :-
    maplist(zero(X),Values,Next), clear_groups(Xs,S,Next,Rest,Best).

zero_prefixes(S,Values,Plan) :-
    findall(probe([S|Xs],true),
            (between(1,S,I), length(Prefix,I), append(Prefix,Tail,Values),
             zeros(I,Zero),append(Zero,Tail,Xs)),Plan).

% The count search masks the highest bit, tries integer divisors, then
% bisects toward the minimum. A decrease can be moved to a later slot.
smaller_counts(S,Bound,Plan) :-
    Masked is S-(1<<msb(S)), Half is S//2, Last is S-1,
    findall(K,(member(E,[1,Masked,Half,S//3,S//5,S//7,S//10,S-2,Last]),
               K is E, K>0),Simple),
    bisect(Half,S,Counts), append(Simple,Counts,Search),
    findall(probe([K|Xs],false),(member(K,Search),zeros(K,Xs)),Deletions),
    Limit is min(7,Last), Bump is min(3,Last),
    findall(probe([K|Xs],false),
            (between(1,Limit,I), member(K,Counts), I=<K, X is S-K, X=<Bound,
             single(K,I,X,Xs)),Redistribute),
    findall(probe([Last|Xs],false),
            (between(1,Bump,I), member(X,[2,4,3,7,8,Bound]), X=<Bound,
             single(Last,I,X,Xs)),Offsets),
    append([Deletions,Redistribute,Offsets],Plan).

bisect(S,S,[]) :- !.
bisect(K,S,[K|Ks]) :- J is max(K+1,(S+K)//2), bisect(J,S,Ks).

single(K,I,X,Xs) :- L is K-1, zeros(L,Rest), nth1(I,Xs,X,Rest).

% A change to any surviving value restarts the size and neighbor sweep.
% Individual readings already seen on the first sweep are not retried.
sweep(N,Values,H,Mode,Known,Plan) :-
    sweep_from(N,Values,H,Mode,Known,0,Plan).

% The retained element sets the starting point for the neighbor probes.
sweep_from(N,Values,H,Mode,Known,Base,Plan) :-
    length(Values,Size), length(Kept,Size), maplist(=(Base),Kept),
    limit(H,Mode,Size,Bound), Start is Size+1,
    list_to_set([Start,H],Sizes),
    findall(extend([K|Kept],16),(member(K,Sizes),between(Start,H,K)),Growth),
    Next is min(Bound,Base+1), list_to_set([Next,Bound],Edges),
    elements(Kept,Edges,Known,Outer),
    findall(extend(Xs,16),member(Xs,Outer),Bounds),
    Last is min(Base+5,Bound), numlist(Next,Last,Small),
    append(Outer,Known,Visited), elements(Kept,Small,Visited,Inner),
    findall(probe(Xs,false),member(Xs,Inner),Interior),
    End is min(Size+5,H),
    findall(Proposal,(between(Start,End,K),
                     adjacent(K,N,H,Mode,Values,Kept,Proposal)),Near),
    findall(P,(between(1,5,_),member(P,Near)),Retries),
    findall(P,(between(1,5,Delta),
               ( K is Size+Delta, K=<H, adjacent(K,N,H,Mode,Values,Kept,P)
               ; Size>=3, K is Size-Delta, K>0, zeros(K,SmallZeros),
                 \+ memberchk([K|SmallZeros],Known), P=probe([K|SmallZeros],false) )),
            First),
    ( Values==Kept -> Restart=[] ; append([Growth,Near,Retries],Restart) ),
    append([Growth,Bounds,First,Interior,Retries,Restart],Plan).

elements(Kept,Choices,Known,Probes) :-
    length(Kept,Size),
    findall([Size|Xs],(nth0(I,Kept,_,Rest),member(X,Choices),nth0(I,Xs,X,Rest),
                       \+ memberchk([Size|Xs],Known)),Probes).

adjacent(K,N,H,_,Values,Kept,probe([K|Kept],false)) :-
    length(Kept,Size), K=\=Size+1, K=\=H, (K=:=N -> Values\==Kept ; true).
adjacent(K,_,H,shared,_,Kept,extend([K],Size)) :-
    length(Kept,Size), H//K=\=H//Size, between(1,5,_).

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
    ( length(Xs,N) -> once(call(Judge,Xs,V)) ; V=interrupted ),
    ( Accepted==true -> V=fail ; true ).

reading(H,X,integer(0,H,X)) :- between(0,H,X).
