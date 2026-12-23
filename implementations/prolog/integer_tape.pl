:- module(integer_tape, [integer_blob/2, replay_integer/3, integer_list_blob/2, exact_integer_choices/3, replay_list/4, replay_marked/6, marked_blob/2,
                         replay_counted/4, replay_counted_sum/5, counted_choices/5]).
:- use_module(v1).
:- use_module(short_deflate, []).
:- use_module(library(base64)).
:- use_module(library(lists)).
:- use_module(library(apply)).

% V1 always emits sub-tag 10. Stop as soon as the last byte can carry
% the sign: 127 fits in one byte, but 128 requires a leading zero.
integer_blob(X,Blob) :- integer_list_blob([X],Blob).

% A recorded sequence can occupy one count slot and 1024 readings.
fits_writer(Count) :- between(0,1025,Count).

integer_list_blob(Xs,Blob) :-
    is_list(Xs), length(Xs,Count), fits_writer(Count),
    phrase((size_le(Count),integer_records(Xs)),Raw),
    encode_records(Raw,Blob).

encode_records(Raw,Blob) :-
    length(Raw,Size),
    ( Size>=9, short_deflate:pack(Raw,Packed), length(Packed,K), K<Size ->
        string_codes(Data,[1|Packed]),
        base64_encoded(Data,Blob,[encoding(octet)])
    ; raw_blob(Raw,Blob) ).

integer_records([]) --> [].
integer_records([X|Xs]) -->
    { integer(X), signed_bytes(X,Bytes), length(Bytes,N) },
    [0,10], size_le(N), Bytes, integer_records(Xs).

signed_bytes(X,[B|Bs]) :-
    B is X /\ 255,
    ( between(-128,127,X) -> Bs=[] ; Y is X>>8, signed_bytes(Y,Bs) ).

size_le(N) -->
    { A is N /\ 255, B is (N>>8) /\ 255, C is (N>>16) /\ 255, D is N>>24 },
    [A,B,C,D].

% Callback replay has a fixed arity. Unlike replay_list/4 it cannot leave
% a suffix unread, even when all of the requested values were valid.
exact_integer_choices(Count,Blob,Values) :-
    integer(Count), fits_writer(Count),
    read_payload(Blob,1048576,Payload), length(Values,Count),
    phrase((u32(Count),integer_values(Values)),Payload).

replay_integer(G,Blob,X) :- replay_list(G,1,Blob,[X]).

replay_list(integer(L,H),sizes(A,B),Blob,Xs) :-
    replay_marked(integer(L,H),A,B,Blob,Xs,_).
replay_list(integer(L,H),N,Blob,Xs) :-
    integer(L), integer(H), L=<H, integer(N), fits_writer(N),
    read_payload(Blob,1048576,Payload),
    phrase(integer_prefix(N,Xs),Payload,_),
    maplist(between(L,H),Xs).

% Check the header before constructing a list from an untrusted count.
replay_counted(G,Mode,Blob,Xs) :-
    counted_choices(G,Mode,Blob,Xs,_).

replay_counted_sum(G,Mode,Blob,Xs,Total) :-
    replay_counted(G,Mode,Blob,Xs), sum_list(Xs,Total).

counted_choices(integer(L,H),Mode,Blob,Xs,[integer(L,H,N)|Nodes]) :-
    integer(L), integer(H), 0=<L, L=<H,
    read_payload(Blob,1048576,Payload),
    phrase(counted_prefix(L,H,Mode,N,Xs,Nodes),Payload,_).

counted_prefix(L,H,Mode,N,Xs,Nodes) -->
    u32(Count), { Count>0 }, integer_values([N]),
    { between(L,H,N), N<Count, Used is N+1, fits_writer(Used), Rest is Count-Used,
      element_bounds(Mode,L,H,N,Low,High), length(Xs,N) },
    integer_values(Xs),
    { maplist(reading(Low,High),Xs,Nodes) },
    suffix(Rest,0).

element_bounds(each,L,H,_,L,H).
element_bounds(shared,_,H,N,0,High) :- High is H // max(1,N).

reading(L,H,X,integer(L,H,X)) :- between(L,H,X).

u32(N) --> [A,B,C,D], { N is A+(B<<8)+(C<<16)+(D<<24) }.

integer_prefix(N,Xs) -->
    u32(Count), { Count>=N, length(Xs,N), Rest is Count-N },
    integer_values(Xs), suffix(Rest,0).

integer_values([]) --> [].
integer_values([X|Xs]) -->
    [0,Tag], width(Tag,N), take(N,Bytes),
    { reverse(Bytes,Rev), signed_value(Rev,Tag,X) },
    integer_values(Xs).

width(10,N) --> !, u32(N).
width(Tag,N) --> { between(0,9,Tag), N is 1<<(Tag mod 5) }.

take(0,[]) --> !.
take(N,[B|Bs]) --> [B], { M is N-1 }, take(M,Bs).

signed_value([],_,0).
signed_value([B|Bs],Tag,X) :-
    ( B>=128, \+ between(5,9,Tag) -> Head is B-256 ; Head=B ),
    foldl(next_byte,Bs,Head,X).
next_byte(B,A,X) :- X is (A<<8)+B.

% Even when a callback consumes no choices, validate every remaining
% declared record, including clone children, before accepting that prefix.
suffix(0,_) --> !.
suffix(N,Depth) --> [Tag], skip_record(Tag,Depth), { M is N-1 }, suffix(M,Depth).
skip_record(0,_) --> [Tag], width(Tag,N), skip_bytes(N).
skip_record(1,_) --> [_].
skip_record(2,_) --> skip_bytes(8).
skip_record(3,_) --> u32(N), skip_bytes(N).
skip_record(4,_) --> u32(N), { K is 4*N }, skip_bytes(K).
skip_record(5,D) --> { D<100, Next is D+1 }, u32(N), suffix(N,Next).
skip_bytes(0) --> !.
skip_bytes(N) --> [_], { K is N-1 }, skip_bytes(K).


% A forced decision consumes one complete slot if present. The stop at
% maximum can be supplied even when the recording has no more slots.
replay_marked(integer(L,H),A,B,Blob,Xs,Nodes) :-
    integer(A), integer(B), 0=<A, A<B, B=<255, integer(L), integer(H), L=<H,
    P is 1-1/(2+min(max(A,5),(B-A)/2)),
    read_payload(Blob,1048576,Payload),
    phrase((u32(Count), marked(0,A,B,Count,L,H,P,Xs,Nodes)),Payload,_).

marked(I,A,B,N,L,H,P,Xs,[marker(P,Go,Forced)|Tail]) -->
    ( {I=:=B} ->
        { Go=false, Forced=true }, suffix(N,0), { Xs=[], Tail=[] }
    ; {N>0, Rest is N-1},
      ( {I<A} -> [Tag], skip_record(Tag,0), { Go=true, Forced=true }
      ; [1,Byte], { Forced=false, (Byte=:=0 -> Go=false ; Go=true) } ),
      ( {Go==false} -> suffix(Rest,0), { Xs=[], Tail=[] }
      ; {Rest>0, Left is Rest-1, J is I+1}, integer_values([X]),
        { between(L,H,X), Xs=[X|More], Tail=[integer(L,H,X)|Nodes] },
        marked(J,A,B,Left,L,H,P,More,Nodes) ) ).

marked_blob(Xs,Blob) :-
    is_list(Xs), length(Xs,N), N=<255, Count is 2*N+1,
    phrase((size_le(Count), marked_records(Xs)),Raw), encode_records(Raw,Blob).

marked_records([]) --> [1,0].
marked_records([X|Xs]) --> [1,1], integer_records([X]), marked_records(Xs).
