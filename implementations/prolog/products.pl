:- module(products, [tuple_run/6, tuple_draw/4]).
:- use_module(sampler).
:- use_module(library(lists)).
:- use_module(library(apply)).
:- meta_predicate tuple_run(+, +, +, 2, -, -).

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

tuple_draw(G,X,Nodes,Child) :-
    layout(G,_,0,_,_,Slots), fresh(Slots,Raw,Child,_),
    maplist(normalize,Slots,Raw,Values,Nodes), phrase(project(G,X),Values).

% Attempts consume parent words lazily. A successful copy spawns a child
% before the next attempt, even if every choice is supplied by the copy.
next(none,_,_,_,fresh,none,R,R).
next(tries(0,_),_,_,_,fresh,none,R,R).
next(tries(N,Source),Groups,Slots,Seen,Prefix,Pending,R0,R) :-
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
        Prefix=Candidate, Pending=tries(Left,Source), R=R4
    ; next(tries(Left,Source),Groups,Slots,Seen,Prefix,Pending,R4,R) ).

tuple_run(G,R0,Budget,Judge,Trace,Result) :-
    layout(G,_,0,_,Pairs,Slots), groups(Pairs,Groups),
    loop(plan(G,Slots,Groups,Judge,Budget),R0,none,[],0,Trace,Result).

loop(Plan,R0,Pending,Seen,N,[trial(X,V,Nodes)|Trace],Result) :-
    Plan=plan(G,Slots,Groups,Judge,Budget),
    next(Pending,Groups,Slots,Seen,Prefix,Remaining,R0,R1),
    ( N=0, Budget>1 -> Child=simple, R=R1 ; spawn(R1,R,Child) ),
    ( Prefix=fresh -> fresh(Slots,Raw,Child,_) ; Raw=Prefix ),
    maplist(normalize,Slots,Raw,Values,Nodes), phrase(project(G,X),Values),
    once(call(Judge,X,V)), Count is N+1,
    ( V=fail -> Trace=[], Result=counterexample(X)
    ; V=pass, ( Count=Budget ; Slots=[] ) -> Trace=[], Result=passed(Count)
    ; V=pass,
      ( Count >= 10, Prefix=fresh, Groups \= [] -> Next=tries(5,Values)
      ; Next=Remaining ),
      loop(Plan,R,Next,[Values|Seen],Count,Trace,Result) ).
