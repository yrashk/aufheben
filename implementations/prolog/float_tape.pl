:- module(float_tape, [float_blob/2, read_float_bits/2]).
:- use_module(ieee).
:- use_module(v1).

% A single V1 float is a little-endian count, a type tag and eight
% binary64 bytes. Always emit the raw envelope, even on compressed input.
float_blob(Raw,Blob) :-
    ( Raw=nan(Bits) ->
        integer(Bits), between(0,0xffffffffffffffff,Bits),
        Bits /\ 0x7fffffffffffffff > 0x7ff0000000000000
    ; float(Raw), \+ float_class(Raw,nan), pattern(64,Raw,Bits) ),
    bytes(8,Bits,Word),
    raw_blob([1,0,0,0,2|Word],Blob).

bytes(0,0,[]) :- !.
bytes(N,Bits,[B|Bs]) :-
    B is Bits /\ 255, Rest is Bits>>8, K is N-1, bytes(K,Rest,Bs).

read_float_bits(Blob,Bits) :-
    string(Blob), string_length(Blob,N), N=<65536,
    read_payload(Blob,13,[1,0,0,0,2|Bytes]),
    length(Bytes,8), word(Bytes,Bits).

word([],0).
word([B|Bs],Bits) :- word(Bs,Rest), Bits is (Rest<<8)+B.
