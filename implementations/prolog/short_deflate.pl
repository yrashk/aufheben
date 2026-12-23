:- module(short_deflate, [pack/2]).
:- use_module(library(assoc)).
:- use_module(library(pairs)).
:- use_module(library(lists)).
:- use_module(library(apply)).

% One V1 block. Match selection follows miniz_oxide 0.8.9 (LICENSE.miniz).
% RFC 1951 writes canonical Huffman codes high bit first and extra bits
% low bit first. The first bit written occupies bit zero of the first byte.
pack(Bytes,[120,156|Body]) :-
    length(Bytes,N), N=<8192,
    empty_assoc(Empty), chains(Bytes,0,Empty,Links),
    tokens(Links,2,Items),
    phrase(block(N,Items),Bits),
    foldl(adler,Bytes,1-0,A-B),
    H is B>>8, I is B /\ 255, J is A>>8, K is A /\ 255,
    octets(Bits,0,0,Body,[H,I,J,K]).

adler(X,A-B,C-D) :- C is (A+X) mod 65521, D is (B+C) mod 65521.
octets(Bits,8,V,[V|Rest],Tail) :- !, octets(Bits,0,0,Rest,Tail).
octets([],N,V,Out,Tail) :- ( N=0 -> Out=Tail ; Out=[V|Tail] ).
octets([B|Bs],N,V,Out,Tail) :-
    W is V \/ (B<<N), M is N+1, octets(Bs,M,W,Out,Tail).

% A chain entry shares both the original suffix and the previous hits.
% Offset zero is reserved for the end of a chain.
chains([],_,_,[]).
chains([A|As],I,T,[at(A,I,[A|As],Hits)|Rest]) :-
    ( I>0, As=[B,C|_] ->
        Key is ((A<<10) xor (B<<5) xor C) /\ 32767,
        ( get_assoc(Key,T,Hits) -> true ; Hits=[] ),
        put_assoc(Key,T,[I-[A|As]|Hits],Next)
    ; Hits=[], Next=T ),
    J is I+1, chains(As,J,Next,Rest).

tokens([],_,[literal(256)]).
tokens([At|Rest],Min,Items) :-
    At=at(A,_,_,_), match(At,Min,N,D),
    ( D=0 -> Items=[literal(A)|More], tokens(Rest,2,More)
    ; N<128, Rest=[Next|_], match(Next,N,_,Longer), Longer>0 ->
        Items=[literal(A)|More], tokens(Rest,N,More)
    ; lengths(L), distances(Ds), slot(L,N,0,Index,Base), slot(Ds,D,0,K,Origin),
      Code is 257+Index, LN is N-Base, DN is D-Origin,
      ( Index=28 -> LW=0 ; LW is max(0,Index//4-1) ), DW is max(0,K//2-1),
      Items=[copy(Code,LN,LW,K,DN,DW)|More],
      Skip is N-1, length(Prefix,Skip), append(Prefix,After,Rest), tokens(After,2,More) ).

lengths([3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258]).
distances([1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145]).
slot([_,B|Bs],N,I,K,V) :- B=<N, !, J is I+1, slot([B|Bs],N,J,K,V).
slot([V|_],_,K,K,V).

match(at(_,I,Bytes,Hits),Min,N,D) :-
    ( Min<32 -> Groups=43 ; Groups=11 ),
    probe(Hits,Bytes,I,Groups,3,Min,0,N,D).
probe([J-S|Js],Bytes,I,G,Left,N,D,Max,Dist) :-
    G>0, N<258, !,
    P is N-1,
    ( nth0(P,Bytes,A), nth0(P,S,A), nth0(N,Bytes,B), nth0(N,S,B) ->
        common(Bytes,S,0,M),
        ( M>N -> Next=M, Offset is I-J ; Next=N, Offset=D ),
        H is G-1, probe(Js,Bytes,I,H,3,Next,Offset,Max,Dist)
    ; Left=1 -> H is G-1, probe(Js,Bytes,I,H,3,N,D,Max,Dist)
    ; K is Left-1, probe(Js,Bytes,I,G,K,N,D,Max,Dist) ).
probe(_,_,_,_,_,N,D,N,D).
common([X|Xs],[X|Ys],N,M) :- N<258, !, K is N+1, common(Xs,Ys,K,M).
common(_,_,N,N).

% Leaves precede newly merged nodes of the same weight.
widths(Symbols,Min,Limit,Widths) :-
    msort(Symbols,S), clumped(S,Counts),
    findall((W-I)-leaf(I),member(I-W,Counts),Nodes),
    keysort(Nodes,Q), max_list([0|Symbols],Last), Size is max(Min,Last+1),
    ( Q=[] -> Table=[] ; merge(Q,Size,Tree), depths(Tree,0,Raw,[]), limit_depths(Raw,Limit,Q,Table) ),
    End is Size-1,
    findall(W,(between(0,End,I), (memberchk(I-W,Table) -> true ; W=0)),Widths).

% Count slots at the deepest allowed level. Splitting the deepest
% shorter code preserves space, then removing a full-length code frees
% one slot. Assign the longest codes to the lightest leaves first.
limit_depths(Raw,Limit,Q,Table) :-
    ( member(_-W,Raw), W>Limit ->
        findall(K,(member(_-D,Raw), K is min(D,Limit)),Clamped),
        findall(S,(member(K,Clamped), S is 1<<(Limit-K)),Slots),
        sum_list(Slots,Used), Extra is Used-(1<<Limit),
        redistribute(Extra,Limit,Clamped,Lengths),
        msort(Lengths,Sorted), reverse(Sorted,Descending),
        maplist(assign_depth,Q,Descending,Table)
    ; Table=Raw ).
assign_depth(_-leaf(I),W,I-W).
redistribute(0,_,Ws,Ws) :- !.
redistribute(N,Limit,Ws,Out) :-
    selectchk(Limit,Ws,Rest), exclude(=(Limit),Rest,Short),
    max_list(Short,K), selectchk(K,Rest,Tail), D is K+1, M is N-1,
    redistribute(M,Limit,[D,D|Tail],Out).

merge([_-Tree],_,Tree).
merge([(X-_)-A,(Y-_)-B|Q],I,Tree) :-
    Z is X+Y, J is I+1, keysort([(Z-I)-node(A,B)|Q],Next), merge(Next,J,Tree).
depths(leaf(I),N,[I-W|Tail],Tail) :- W is max(1,N).
depths(node(A,B),N,Start,Tail) :-
    K is N+1, depths(A,K,Start,Mid), depths(B,K,Mid,Tail).

codes(Widths,Map) :-
    findall(W-I,(nth0(I,Widths,W), W>0),Pairs), keysort(Pairs,Sorted),
    empty_assoc(T), foldl(assign,Sorted,code(0,0,T),code(_,_,Map)).
assign(W-I,code(N,Prev,T),code(Next,W,U)) :-
    C is N<<(W-Prev), Next is C+1, put_assoc(I,T,C-W,U).

little(_,0) --> !.
little(X,N) --> { B is X /\ 1, Y is X>>1, M is N-1 }, [B], little(Y,M).
symbol(Map,I) --> { get_assoc(I,Map,C-W) }, big(C,W).
big(_,0) --> !.
big(C,W) --> { K is W-1, B is (C>>K) /\ 1 }, [B], big(C,K).

block(N,Items) -->
    header(N,Items,L,D), { codes(L,LC), codes(D,DC) }, write_items(Items,LC,DC).
write_items([],_,_) --> [].
write_items([literal(I)|Xs],L,D) --> symbol(L,I), write_items(Xs,L,D).
write_items([copy(I,A,B,K,C,E)|Xs],L,D) -->
    symbol(L,I), little(A,B), symbol(D,K), little(C,E), write_items(Xs,L,D).

lit(literal(I),I).
lit(copy(I,_,_,_,_,_),I).

header(N,_,L,D) --> { N<48 }, !, little(3,3),
    { findall(W,(between(0,287,I),(I<144 -> W=8 ; I<256 -> W=9 ; I<280 -> W=7 ; W=8)),L),
      length(D,32), maplist(=(5),D) }.
header(_,Items,L,D) -->
    { maplist(lit,Items,Lits), widths(Lits,257,15,L), length(L,LN), A is LN-257,
      findall(K,member(copy(_,_,_,K,_,_),Items),Ds), widths(Ds,1,15,D), length(D,DN), B is DN-1,
      append(L,D,LD), clumped(LD,Groups), phrase(runs(Groups),Runs),
      findall(I,member(run(I,_,_),Runs),Rs), widths(Rs,19,7,W),
      codes(W,Table), Order=[16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15],
      findall(V,(member(I,Order),nth0(I,W,V)),Values),
      findall(N,(nth1(N,Values,X),X>0),Used), max_list([4|Used],Count),
      C is Count-4, length(Prefix,Count), append(Prefix,_,Values) },
    little(5,3), little(A,5), little(B,5), little(C,4), write_lengths(Prefix), write_runs(Runs,Table).

write_lengths([]) --> [].
write_lengths([W|Rest]) --> little(W,3), write_lengths(Rest).
write_runs([],_) --> [].
write_runs([run(I,V,W)|Xs],T) --> symbol(T,I), little(V,W), write_runs(Xs,T).
runs([]) --> [].
runs([W-N|Rest]) -->
    ( {W=0} -> repeats(W,N) ; [run(W,0,0)], {K is N-1}, repeats(W,K) ), runs(Rest).
repeats(_,0) --> !.
repeats(W,N) --> { N<3 }, !, [run(W,0,0)], {M is N-1}, repeats(W,M).
repeats(0,N) --> { N=<10 }, !, {A is N-3}, [run(17,A,3)].
repeats(0,N) --> !, { K is min(N,138), A is K-11, M is N-K }, [run(18,A,7)], repeats(0,M).
repeats(W,N) --> { K is min(N,6), A is K-3, M is N-K }, [run(16,A,2)], repeats(W,M).
