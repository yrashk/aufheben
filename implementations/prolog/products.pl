:- module(products, [product_run/6, product_run/7, product_draw/4]).
:- use_module(sampler).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- meta_predicate product_run(+, +, +, 2, -, -).
:- meta_predicate product_run(+, +, +, 2, -, -, -).

% Compile a fixed product once. Leaves map the flat tape to callback fields.
% Labels describe generator shapes, independently of individual bounds.
layout(G, Label, A, B, [Label-(A-B)|Tail], Slots) :-
    fields(G,Label,A,B,Tail,Slots).

fields(tuple(Parts), tuple(Labels), A,B, Groups, Slots) :-
    members(Parts,Labels,A,B,Groups,Slots).
fields(constant(_), constant, A,A, [], []).
fields(boolean(P), boolean, A,B, [flag-(A-B)], [boolean(P)]) :- B is A+1.
fields(integer(L,H), integer, A,B, [int-(A-B)], [integer(L,H)]) :- B is A+1.
fields(affine(G,_,_), affine, A,B, Groups, Slots) :- layout(G,_,A,B,Groups,Slots).
fields(sample(Xs), sample, A,B, [int-(A-B)], [integer(0,H)]) :-
    length(Xs,N), N>0, H is N-1, B is A+1.

members([],[],A,A,[],[]).
members([P|Ps],[L|Ls],A,B,Groups,Slots) :-
    layout(P,L,A,M,G1,S1),
    members(Ps,Ls,M,B,G2,S2),
    append(G1,G2,Groups), append(S1,S2,Slots).

project(tuple(Parts),Xs) --> projected(Parts,Xs).
project(constant(X),X) --> [].
project(boolean(_),X) --> [X].
project(integer(_,_),X) --> [X].
project(affine(G,A,B),X) --> project(G,Y), { X is A*Y+B }.
project(sample(Xs),X) --> [I], { nth0(I,Xs,X) }.
projected([],[]) --> [].
projected([G|Gs],[X|Xs]) --> project(G,X), projected(Gs,Xs).

groups(Pairs,Groups) :-
    findall(Label,member(Label-_,Pairs),All), list_to_set(All,Labels),
    findall(Spans,(member(L,Labels),findall(S,member(L-S,Pairs),Raw),
                   sort(Raw,Spans),Spans=[_,_|_]),Groups).

fresh([],[],S,S).
fresh([Slot|Slots],[V|Vs],S0,S) :- choose(Slot,V,S0,S1), fresh(Slots,Vs,S1,S).
normalize(boolean(P),V,X,boolean(P,X)) :-
    ( P =:= 1 -> X=true ; P =:= 0 -> X=false ; X=V ).
normalize(integer(L,H),V,X,integer(L,H,X)) :-
    ( between(L,H,V) -> X=V
    ; C is max(L,min(0,H)), (C < H -> X is C+1 ; X is max(L,C-1)) ).

plan(counted(H,Mode),[],[integer(0,H)]) :-
    integer(H), between(0,1024,H), memberchk(Mode,[shared,each]).
% A dependent callback has three top-level integer draws. Its structural
% groups stay fixed. The concrete bounds of slot three belong to the
% donor case and must be recomputed when a copy changes the endpoints.
plan(dependent(L,H),Pairs,Slots) :-
    Base=integer(L,H), members([Base,Base,Base],_,0,3,Pairs,Slots).
plan(tuple(Parts),Pairs,Slots) :- layout(tuple(Parts),_,0,_,Pairs,Slots).

product_draw(G,X,Nodes,Child) :-
    plan(G,_,Slots), materialize(G,Slots,fresh,Child,X,_,Nodes,_).

% A copy can change the leading count. Recompute each element bound,
% discard an unused suffix or draw any missing values from this child.
materialize(counted(H,Mode),[Count],Prefix,Child,Xs,[N|Xs],
            [integer(0,H,N)|Nodes],[Count|Slots]) :-
    ( Prefix=fresh -> choose(Count,N,Child,S), Saved=[]
    ; Prefix=[N|Saved], S=Child ),
    ( Mode=shared -> Limit is H // max(1,N) ; Limit=H ),
    length(Slots,N), maplist(=(integer(0,Limit)),Slots),
    fill(Slots,Saved,S,Raw), maplist(normalize,Slots,Raw,Xs,Nodes).
materialize(dependent(L,H),_,Prefix,Child,triple(A,B,X),[A,B,X],Nodes,Slots) :-
    Base=integer(L,H),
    ( Prefix=fresh -> choose(Base,A,Child,S1), choose(Base,B,S1,S2)
    ; Prefix=[A,B,_] ),
    Lo is min(A,B), Hi is max(A,B),
    ( Prefix=fresh -> choose(integer(Lo,Hi),X,S2,_)
    ; Prefix=[_,_,Y], ( between(Lo,Hi,Y) -> X=Y ; X is max(Lo,min(0,Hi)) ) ),
    Slots=[Base,Base,integer(Lo,Hi)],
    Nodes=[integer(L,H,A),integer(L,H,B),integer(Lo,Hi,X)].
materialize(tuple(Parts),Slots,Prefix,Child,X,Values,Nodes,Slots) :-
    ( Prefix=fresh -> fresh(Slots,Raw,Child,_) ; Raw=Prefix ),
    maplist(normalize,Slots,Raw,Values,Nodes), phrase(project(tuple(Parts),X),Values).

fill([],_,_,[]) :- !.
fill(Slots,[],S,Raw) :- !, fresh(Slots,Raw,S,_).
fill([_|Slots],[X|Saved],S,[X|Xs]) :- fill(Slots,Saved,S,Xs).

% Each counted draw creates two span labels, the integer generator and
% its primitive choice. Their ranges coincide but both are selectable.
copy_groups(counted(_,_),_,[N|_],Groups) :- !,
    ( N=0 -> Groups=[]
    ; findall(I-J,(between(0,N,I),J is I+1),Ranges), Groups=[Ranges,Ranges] ).
copy_groups(_,Fixed,_,Fixed).

% Attempts consume parent words lazily. A successful copy spawns a child
% before the next attempt, even if every choice is supplied by the copy.
next(none,_,fresh,none,R,R).
next(tries(0,_,_,_),_,fresh,none,R,R).
next(tries(N,Source,Slots,Groups),Seen,Prefix,Pending,R0,R) :-
    N>0, Left is N-1,
    sampler:pick(Groups,Group,R0,R1), length(Group,Size), Last is Size-1,
    sampler:index(Size,I,R1,R2), sampler:index(Last,J0,R2,R3),
    ( J0 >= I -> J is J0+1 ; J=J0 ),
    First is min(I,J), Second is max(I,J),
    nth0(First,Group,A-B), nth0(Second,Group,C-D),
    ( A<B, C<D, nth0(A,Slots,Slot), nth0(C,Slots,Slot) ->
        sampler:word(W,R3,R4),
        length(Before,A), Len is B-A, length(Xs,Len), Gap is C-B, length(Middle,Gap),
        Width is D-C, length(Ys,Width),
        append([Before,Xs,Middle,Ys,After],Source),
        ( W>>63 =:= 1 -> Copy=Xs ; Copy=Ys ),
        append([Before,Copy,Middle,Copy,After],Candidate)
    ; R4=R3, Candidate=none ),
    ( Candidate \== none, \+ memberchk(Candidate,Seen) ->
        Prefix=Candidate, Pending=tries(Left,Source,Slots,Groups), R=R4
    ; next(tries(Left,Source,Slots,Groups),Seen,Prefix,Pending,R4,R) ).

product_run(G,R0,Budget,Judge,Trace,Result) :-
    product_run(G,R0,Budget,Judge,Trace,Result,_).

product_run(G,R0,Budget,Judge,Trace,Result,State) :-
    plan(G,Pairs,Slots), groups(Pairs,Groups),
    loop(plan(G,Slots,Groups,Judge,Budget),R0,none,[],0,0,Trace,Result,State).

loop(Plan,R0,Pending,Seen,Valid,Invalid,[trial(X,V,Nodes)|Trace],Result,State) :-
    Plan=plan(G,Slots,Fixed,Judge,Budget),
    next(Pending,Seen,Prefix,Remaining,R0,R1),
    ( Seen=[], Budget>1 -> Child=simple, R=R1 ; spawn(R1,R,Child) ),
    materialize(G,Slots,Prefix,Child,X,Values,Nodes,Bounds),
    once(call(Judge,X,V)),
    ( V=fail -> Trace=[], Result=counterexample(X), State=R
    ; V=pass ->
        Count is Valid+1,
        ( (Count=Budget ; Slots=[]) -> Trace=[], Result=passed(Count), State=R
        ; ( Count >= 10, Prefix=fresh,
            copy_groups(G,Fixed,Values,Groups), Groups \= [] ->
              Next=tries(5,Values,Bounds,Groups)
          ; Next=Remaining ),
          loop(Plan,R,Next,[Values|Seen],Count,Invalid,Trace,Result,State) )
    ; V=reject(Suppress) ->
        Missed is Invalid+1,
        ( rejection_limit(Valid,Missed,Suppress,Outcome) -> Trace=[], Result=Outcome, State=R
        ; loop(Plan,R,Remaining,[Values|Seen],Valid,Missed,Trace,Result,State) )
    ).
